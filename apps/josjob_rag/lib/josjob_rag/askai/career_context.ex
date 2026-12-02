defmodule JosjobRag.Askai.CareerContext do
  @moduledoc "Live career evidence, using public vacancies and explicitly opted-in owned skills."
  alias JosjobJob.{CurriculumVitae, Listings}
  alias JosjobLrn.Learning
  alias JosjobRag.{ApplicationSuggestions, CandidateProfile, CategoryRanking, Text}
  alias JosjobRag.Askai.{CareerSearch, Evidence}

  def load(user, context, question, opts \\ []) do
    include_cv? = context["include_my_cv"] == true
    cv = if include_cv?, do: saved_cv(user), else: nil

    with {:ok, jobs, match} <- jobs(user, context, cv, question, opts) do
      suggestions =
        if include_cv? and context["job_id"] do
          case ApplicationSuggestions.get(user, context["job_id"]) do
            {:ok, value} -> value
            _ -> nil
          end
        end

      org_ids = user |> Josjob.Authz.member_orgs() |> Enum.map(& &1.id)
      courses = Learning.visible_courses(org_ids)

      query =
        if(opts[:related],
          do: Enum.join(opts[:search_terms] || [], " "),
          else: get_in(context, ["filters", "q"]) || question
        )

      tokens = CareerSearch.terms(query)
      recommended = if suggestions, do: Enum.map(suggestions.courses, & &1.id), else: []

      courses =
        courses
        |> Enum.filter(
          &(&1.id in recommended or
              (tokens != [] and overlap(tokens, "#{&1.title} #{&1.description}") == length(tokens)))
        )
        |> Enum.sort_by(
          &{if(&1.id in recommended, do: 0, else: 1),
           -overlap(tokens, "#{&1.title} #{&1.description}"), &1.id}
        )
        |> Enum.take(2)

      job_evidence =
        Enum.map(jobs, &job_evidence(&1, if(context["job_id"], do: suggestions, else: nil)))

      profile = if cv && cv["skills"] != [], do: [profile_evidence(cv)], else: []
      # Reserve context slots for profile and learning suggestions.
      evidence =
        (Enum.take(job_evidence, 6 - length(profile) - length(courses)) ++
           profile ++ Enum.map(courses, &course_evidence/1))
        |> Evidence.bound()

      {:ok,
       %{
         evidence: evidence,
         retrieval_match:
           if(match == "none" and courses != [],
             do: if(opts[:related], do: "related", else: "direct"),
             else: match
           ),
         search_plan: opts,
         retrieval_method: "structured",
         cv_context:
           if(include_cv?, do: if(profile == [], do: "missing", else: "included"), else: "off")
       }}
    end
  end

  defp jobs(_user, %{"job_id" => id}, _cv, _question, _opts) do
    case Listings.get(nil, id) do
      {:ok, %{status: "active"} = job} -> {:ok, [job], "direct"}
      _ -> {:error, :not_found}
    end
  end

  defp jobs(user, context, cv, question, opts) do
    filters = Map.merge(context["filters"] || %{}, %{"scope" => "browse", "page_size" => 10})
    # With no CV opt-in, even the user's usual private ranking facts are excluded.
    result = if cv, do: CategoryRanking.list(user, cv, filters), else: Listings.list(nil, filters)

    case result do
      {:ok, page} ->
        cond do
          String.trim(filters["q"] || "") != "" ->
            {:ok, Enum.take(page.jobs, 5), if(page.jobs == [], do: "none", else: "direct")}

          opts[:related] != true and CareerSearch.terms(question) == [] ->
            {:ok, Enum.take(page.jobs, 5), if(page.jobs == [], do: "none", else: "overview")}

          true ->
            families = opts[:role_families] || []

            query =
              if(opts[:related],
                do:
                  Enum.join(
                    (opts[:search_terms] || []) ++ CategoryRanking.role_search_terms(families),
                    " "
                  ),
                else: question
              )

            with {:ok, matches} <-
                   CareerSearch.jobs(query, filters,
                     match: if(opts[:related], do: :any, else: :all)
                   ) do
              matches =
                if opts[:related] == true and families != [],
                  do:
                    Enum.filter(matches, fn job ->
                      Enum.any?(CategoryRanking.categories(job), &(&1 in families))
                    end),
                  else:
                    if(opts[:related],
                      do:
                        Enum.filter(matches, &title_alias?(&1.title, opts[:search_terms] || [])),
                      else: matches
                    )

              jobs = matches

              jobs =
                if cv && matches != [],
                  do: cv |> CategoryRanking.rank(jobs) |> Enum.map(& &1.job),
                  else: jobs

              {:ok, Enum.take(jobs, 5),
               cond do
                 jobs == [] -> "none"
                 opts[:related] -> "related"
                 true -> "direct"
               end}
            end
        end

      {:error, {:invalid_params, _}} ->
        {:error, :invalid_params}

      _ ->
        {:error, :unavailable}
    end
  end

  def saved_cv(user) do
    facts = CurriculumVitae.matching_facts(user)

    facts =
      if is_map(facts) and Map.has_key?(facts, "skills") do
        facts
      else
        case CandidateProfile.cv(user) do
          {:ok, cv} -> cv
          _ -> %{"skills" => CurriculumVitae.get_for(user).skills}
        end
      end

    # Skills and derived role tags only: never pass identity, contact fields or PDFs.
    %{"skills" => Text.requirement_list(facts["skills"] || []), "experience" => []}
  end

  defp job_evidence(job, suggestions) do
    facts =
      Map.take(job, [
        :title,
        :description,
        :location,
        :requirements,
        :employment_type,
        :work_mode,
        :salary_min,
        :salary_max,
        :currency,
        :synthetic
      ])

    facts = Map.update!(facts, :description, &String.slice(&1, 0, 700))
    facts = Map.put(facts, :company, job.organization.name)

    facts =
      if suggestions,
        do:
          Map.put(
            facts,
            :skill_comparison,
            Map.take(suggestions, [:status, :matched_skills, :missing_skills, :uncovered_skills])
          ),
        else: facts

    Evidence.new(
      "job",
      job.id,
      job.title,
      Jason.encode!(facts),
      "/jobs/#{job.id}",
      {job.updated_at, facts}
    )
  end

  defp profile_evidence(cv),
    do:
      Evidence.new(
        "my_profile",
        "self",
        "My saved CV skills",
        Jason.encode!(cv),
        "/dashboard?view=jobs&tab=curriculum-vitae",
        cv
      )

  defp course_evidence(course) do
    facts = Map.take(course, [:title, :description, :price_cents, :currency])
    facts = Map.update!(facts, :description, &String.slice(&1 || "", 0, 700))

    Evidence.new(
      "course",
      course.id,
      course.title,
      Jason.encode!(facts),
      "/explore?course_id=#{course.id}",
      facts
    )
  end

  def terms(text) do
    stop =
      ~w(the and what how does this that with from for are can about please explain saya yang dan apa bagaimana untuk dengan dari ini itu jelaskan)

    Regex.scan(~r/[\p{L}\p{N}+#.]+/u, String.downcase(text))
    |> List.flatten()
    |> Enum.filter(&(String.length(&1) > 2 and &1 not in stop))
    |> Enum.uniq()
    |> Enum.take(20)
  end

  defp overlap(tokens, text), do: Enum.count(tokens, &String.contains?(String.downcase(text), &1))

  defp title_alias?(title, aliases) do
    Enum.any?(aliases, fn alias_name ->
      Regex.match?(
        ~r/(?:^|[^\p{L}\p{N}])#{Regex.escape(String.downcase(alias_name))}(?:$|[^\p{L}\p{N}])/u,
        String.downcase(title)
      )
    end)
  end
end
