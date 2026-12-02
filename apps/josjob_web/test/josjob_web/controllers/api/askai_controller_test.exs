defmodule JosjobWeb.Api.AskaiControllerTest do
  use JosjobWeb.ConnCase, async: false
  import JosjobWeb.JobFixtures, except: [user!: 0]
  alias JosjobLrn.Learning.{Class, Course, Enrollment, Section}
  alias JosjobRag.Askai.{IndexDocument, Sources}
  alias JosjobDoc.Documents.Document

  setup do
    config = Application.get_env(:josjob_rag, :askai)
    answerer = Application.get_env(:josjob_web, :askai_answerer)
    planner = Application.get_env(:josjob_web, :askai_role_planner)
    Application.put_env(:josjob_rag, :askai, enabled: true)
    Application.put_env(:josjob_web, :askai_answerer, JosjobWeb.TestAskaiAnswerer)
    Application.put_env(:josjob_web, :askai_role_planner, JosjobWeb.TestAskaiAnswerer)
    Application.put_env(:josjob_web, :askai_test_pid, self())

    on_exit(fn ->
      Application.put_env(:josjob_rag, :askai, config)

      if answerer,
        do: Application.put_env(:josjob_web, :askai_answerer, answerer),
        else: Application.delete_env(:josjob_web, :askai_answerer)

      Application.delete_env(:josjob_web, :askai_test_pid)
      Application.delete_env(:josjob_web, :askai_test_hook)
      Application.delete_env(:josjob_web, :askai_test_answer)
      Application.delete_env(:josjob_web, :askai_test_role_plan)

      if planner,
        do: Application.put_env(:josjob_web, :askai_role_planner, planner),
        else: Application.delete_env(:josjob_web, :askai_role_planner)
    end)

    user = user!()
    employer = user!()
    org = organization!(employer)
    job = job!(org, employer)
    %{user: user, employer: employer, org: org, job: job}
  end

  defp user! do
    Josjob.Accounts.User
    |> Ash.Changeset.for_create(:register_with_email, %{
      email: "askai-#{System.unique_integer([:positive])}@gmail.com",
      full_name: "AskAI learner",
      password: "password123"
    })
    |> Ash.create!(authorize?: false)
  end

  defp payload(context \\ %{"mode" => "career"}) do
    %{
      "request_id" => Ecto.UUID.generate(),
      "question" => "Explain database transactions and SQL",
      "context" => context
    }
  end

  defp ask(c, context, status \\ 200) do
    c.conn
    |> auth(c.user)
    |> post(~p"/api/askai/questions", payload(context))
    |> json_response(status)
  end

  defp learning!(c, enroll? \\ true) do
    section =
      Section
      |> Ash.Changeset.for_create(:create, %{name: "AskAI learning"})
      |> Ash.create!(authorize?: false)

    course =
      Course
      |> Ash.Changeset.for_create(:create, %{
        title: "Database transactions",
        description: "SQL learning",
        section_id: section.id,
        is_public: true
      })
      |> Ash.create!(authorize?: false)

    class =
      Class
      |> Ash.Changeset.for_create(:create, %{
        course_id: course.id,
        organization_id: c.org.id,
        instructor_id: c.employer.id
      })
      |> Ash.create!(authorize?: false)

    if enroll? do
      Enrollment
      |> Ash.Changeset.for_create(:create, %{class_id: class.id, student_id: c.user.id})
      |> Ash.create!(authorize?: false)
    end

    doc =
      Document
      |> Ash.Changeset.for_create(:create, %{
        title: "Transactions guide",
        url: "https://materials.example.test/transactions.txt",
        mime_type: "text/plain",
        course_id: course.id,
        user_id: c.employer.id,
        organization_id: c.org.id,
        description:
          "Database transactions group SQL statements. A transaction is atomic: all statements commit together or roll back together. Isolasi menjaga transaksi terpisah."
      })
      |> Ash.create!(authorize?: false)

    context = %{"mode" => "learning", "course_id" => course.id, "class_id" => class.id}
    %{course: course, class: class, doc: doc, context: context}
  end

  defp index!(doc) do
    assert {:ok, _} = Sources.ensure([doc])
    assert :ok = IndexDocument.index(doc, extractor: JosjobWeb.TestAskaiText)
  end

  test "requires authentication and keeps the feature disabled by default", c do
    assert c.conn |> post(~p"/api/askai/questions", payload()) |> json_response(401)
    Application.put_env(:josjob_rag, :askai, enabled: false)
    assert %{"error" => "disabled"} = ask(c, %{"mode" => "career"}, 503)
    refute_receive {:evidence, _}
  end

  test "validates contexts, limits, UUIDs and forbids client ownership overrides", c do
    for context <- [
          %{"mode" => "learning"},
          %{"mode" => "career", "user_id" => c.employer.id},
          %{"mode" => "career", "include_my_cv" => "true"},
          %{"mode" => "career", "filters" => %{"scope" => "manage"}},
          %{"mode" => "career", "filters" => []}
        ] do
      assert %{"error" => "invalid_params"} = ask(c, context, 422)
    end

    request = payload() |> Map.put("question", String.duplicate("x", 2001))
    assert c.conn |> auth(c.user) |> post(~p"/api/askai/questions", request) |> json_response(422)
  end

  test "career mode cites public jobs and never includes CV skills without opt-in", c do
    {:ok, _} = JosjobJob.CurriculumVitae.save_for(c.user, %{"skills" => ["SecretSkill"]})
    data = ask(c, %{"mode" => "career", "job_id" => c.job.id})["data"]
    assert data["status"] == "answered"
    assert data["cv_context"] == "off"
    assert data["retrieval_method"] == "structured"
    assert [%{"kind" => "job", "source_id" => id}] = data["citations"]
    assert id == c.job.id
    assert_receive {:evidence, evidence}

    refute Enum.any?(
             evidence,
             &(&1.kind == "my_profile" or String.contains?(&1.text, "SecretSkill"))
           )
  end

  test "career opt-in includes only owned reviewed skills and deterministic gaps", c do
    {:ok, _} = JosjobJob.CurriculumVitae.save_for(c.user, %{"skills" => ["Elixir"]})
    {:ok, _} = JosjobJob.CurriculumVitae.save_for(c.employer, %{"skills" => ["OtherSecret"]})
    data = ask(c, %{"mode" => "career", "job_id" => c.job.id, "include_my_cv" => true})["data"]
    assert data["cv_context"] == "included"
    assert_receive {:evidence, evidence}
    assert Enum.any?(evidence, &(&1.kind == "my_profile" and String.contains?(&1.text, "Elixir")))
    assert Enum.any?(evidence, &String.contains?(&1.text, "missing_skills"))
    refute Enum.any?(evidence, &String.contains?(&1.text, "OtherSecret"))
    refute Enum.any?(evidence, &String.contains?(&1.text, to_string(c.user.email)))
  end

  test "career mode excludes draft and expired jobs even for their owner", c do
    for status <- ["draft", "expired"] do
      job = job!(c.org, c.employer, %{"status" => status})

      assert %{"error" => "not_found"} =
               ask(%{c | user: c.employer}, %{"mode" => "career", "job_id" => job.id}, 404)
    end

    refute_receive {:evidence, _}
  end

  test "a role in the question retrieves older listings without a role filter", c do
    target =
      job!(c.org, c.employer, %{
        "title" => "Elixir Engineer",
        "requirements" => ["Elixir", "Phoenix"]
      })

    for _ <- 1..7 do
      job!(c.org, c.employer, %{
        "title" => "Accountant",
        "description" => "Prepare tax reports",
        "requirements" => ["Accounting"]
      })
    end

    hidden = job!(c.org, c.employer, %{"title" => "Elixir Engineer", "status" => "draft"})
    request = payload() |> Map.put("question", "What skills do I need for an Elixir role?")

    data =
      c.conn
      |> auth(c.user)
      |> post(~p"/api/askai/questions", request)
      |> json_response(200)
      |> Map.fetch!("data")

    assert data["status"] == "answered"
    assert Enum.any?(data["citations"], &(&1["source_id"] == target.id))
    refute Enum.any?(data["citations"], &(&1["source_id"] == hidden.id))
  end

  test "clarification is a chat question and its reply includes the original request", c do
    Application.put_env(:josjob_web, :askai_test_answer, %{
      status: "needs_clarification",
      answer: "Which role would you like to explore?",
      citation_ids: [],
      provider: "fixture",
      model: "fixture"
    })

    request = payload() |> Map.put("question", "What skills should I build?")

    data =
      c.conn
      |> auth(c.user)
      |> post(~p"/api/askai/questions", request)
      |> json_response(200)
      |> Map.fetch!("data")

    assert data["status"] == "needs_clarification"
    assert data["answer"] == "Which role would you like to explore?"
    assert data["citations"] == []

    Application.delete_env(:josjob_web, :askai_test_answer)

    reply =
      payload()
      |> Map.put("question", "Elixir developer")
      |> Map.put("clarification_for", "What skills should I build?")

    data =
      c.conn
      |> auth(c.user)
      |> post(~p"/api/askai/questions", reply)
      |> json_response(200)
      |> Map.fetch!("data")

    assert data["status"] == "answered"

    assert_receive {:askai_question,
                    %{
                      latest_message: "Elixir developer",
                      message: resolved,
                      clarification_for: "What skills should I build?",
                      selected_job: false
                    }}

    assert resolved =~ "What skills should I build?"
    assert resolved =~ "User's clarification reply:\nElixir developer"

    for invalid <- [[], %{}, String.duplicate("x", 4001)] do
      request = payload() |> Map.put("clarification_for", invalid)

      assert c.conn
             |> auth(c.user)
             |> post(~p"/api/askai/questions", request)
             |> json_response(422)
    end
  end

  test "a short backend reply resolves the original skills request and recovers a repeated role question",
       c do
    job!(c.org, c.employer, %{"title" => "Backend Engineer"})

    Application.put_env(:josjob_web, :askai_test_answer, fn question, evidence ->
      assert question.role_families == ["backend"]
      assert question.latest_message == "backend"
      assert question.message =~ "What skills should I build next?"
      assert question.message =~ "User's clarification reply:\nbackend"

      if question[:retry_role_clarification] do
        id = hd(evidence).id

        %{
          status: "answered",
          answer: "Backend skills from the listing [#{id}].",
          citation_ids: [id],
          provider: "fixture",
          model: "fixture"
        }
      else
        %{
          status: "needs_clarification",
          answer: "Which role would you like to explore?",
          citation_ids: [],
          provider: "fixture",
          model: "fixture"
        }
      end
    end)

    request =
      payload()
      |> Map.put("question", "backend")
      |> Map.put("clarification_for", "What skills should I build next?")

    data =
      c.conn
      |> auth(c.user)
      |> post(~p"/api/askai/questions", request)
      |> json_response(200)
      |> Map.fetch!("data")

    assert data["status"] == "answered"
    assert data["citations"] != []
    assert_receive {:askai_question, %{latest_message: "backend"}}
    assert_receive {:askai_question, %{latest_message: "backend", retry_role_clarification: true}}
    refute_receive {:askai_question, _}
  end

  test "a provider that keeps repeating an answered role question is stopped after one retry",
       c do
    Application.put_env(:josjob_web, :askai_test_answer, %{
      status: "needs_clarification",
      answer: "Which role would you like to explore?",
      citation_ids: [],
      provider: "fixture",
      model: "fixture"
    })

    request =
      payload()
      |> Map.put("question", "backend")
      |> Map.put("clarification_for", "What skills should I build next?")

    data = c.conn |> auth(c.user) |> post(~p"/api/askai/questions", request) |> json_response(503)
    assert data["error"] == "answer_unavailable"
    assert_receive {:askai_question, %{latest_message: "backend"}}
    assert_receive {:askai_question, %{retry_role_clarification: true}}
    refute_receive {:askai_question, _}
  end

  test "new missing details and a rejected role do not trigger a recovery retry", c do
    for {reply, clarification} <- [
          {"backend", "Which location are you targeting?"},
          {"not backend", "Which role would you like to explore?"}
        ] do
      Application.put_env(:josjob_web, :askai_test_answer, %{
        status: "needs_clarification",
        answer: clarification,
        citation_ids: [],
        provider: "fixture",
        model: "fixture"
      })

      request =
        payload()
        |> Map.put("question", reply)
        |> Map.put("clarification_for", "What skills should I build next?")

      data =
        c.conn
        |> auth(c.user)
        |> post(~p"/api/askai/questions", request)
        |> json_response(200)
        |> Map.fetch!("data")

      assert data["status"] == "needs_clarification"
      assert_receive {:askai_question, %{latest_message: ^reply}}
      refute_receive {:askai_question, _}
    end
  end

  test "grouped citation markers still require every source to exist" do
    evidence = [%{id: "S1"}, %{id: "S2"}]

    assert JosjobWeb.Askai.validate_citations(
             %{status: "answered", answer: "Skills [S1, S2]", citation_ids: ["S1", "S2"]},
             evidence
           ) == evidence

    assert JosjobWeb.Askai.validate_citations(
             %{status: "answered", answer: "Skills [S1, S9]", citation_ids: ["S1", "S9"]},
             evidence
           ) == []

    assert JosjobRag.Askai.CareerSearch.terms(
             "What skills do I need for an Elixir developer role? Cite your sources."
           ) == ["elixir"]
  end

  test "clarifying questions cannot bypass citation validation for claims or links", c do
    for {text, ids} <- [{"A claim [S1]", ["S1"]}, {"Visit https://example.com", []}] do
      Application.put_env(:josjob_web, :askai_test_answer, %{
        status: "needs_clarification",
        answer: text,
        citation_ids: ids,
        provider: "fixture",
        model: "fixture"
      })

      assert ask(c, %{"mode" => "career", "job_id" => c.job.id})["data"]["status"] ==
               "insufficient_context"
    end
  end

  test "no saved CV and no evidence produce honest states", c do
    data = ask(c, %{"mode" => "career", "job_id" => c.job.id, "include_my_cv" => true})["data"]
    assert data["cv_context"] == "missing"
    data = ask(c, %{"mode" => "career", "filters" => %{"q" => "absent-skill-xyz"}})["data"]
    assert data["status"] == "answered"
    assert data["answer_basis"] == "general_knowledge"
    assert data["citations"] == []
  end

  test "an absent role receives labelled general knowledge without unrelated listings", c do
    job!(c.org, c.employer, %{
      "title" => "Customer Support Specialist",
      "description" => "Support marine biologist clients.",
      "requirements" => ["Customer Service"]
    })

    Application.put_env(:josjob_web, :askai_test_role_plan, %{
      role: "marine biologist",
      search_terms: ["marine biology"],
      role_families: []
    })

    Application.put_env(:josjob_web, :askai_test_answer, fn question, evidence ->
      assert question.knowledge_only
      assert question.target_role == "marine biologist"
      assert evidence == []

      %{
        status: "general_answer",
        answer: "Study ecology and field research methods.",
        citation_ids: [],
        provider: "fixture",
        model: "fixture"
      }
    end)

    request =
      payload()
      |> Map.put("question", "marine biologist")
      |> Map.put("clarification_for", "What skills should I build next?")

    data =
      c.conn
      |> auth(c.user)
      |> post(~p"/api/askai/questions", request)
      |> json_response(200)
      |> Map.fetch!("data")

    assert data["status"] == "answered"
    assert data["answer_basis"] == "general_knowledge"
    assert data["retrieval_match"] == "none"
    assert data["citations"] == []
    assert data["related_sources"] == []
  end

  test "semantic family tags return related public roles while preserving explicit filters", c do
    devops =
      job!(c.org, c.employer, %{
        "title" => "DevOps Engineer",
        "requirements" => ["Docker", "Kubernetes"]
      })

    hidden = job!(c.org, c.employer, %{"title" => "DevOps Engineer", "status" => "draft"})
    elsewhere = job!(c.org, c.employer, %{"title" => "DevOps Engineer", "location" => "Jakarta"})

    Application.put_env(:josjob_web, :askai_test_role_plan, %{
      role: "MLOps",
      search_terms: ["devops"],
      role_families: ["infrastructure"]
    })

    request =
      payload(%{"mode" => "career", "filters" => %{"location" => "Bandung"}})
      |> Map.put("question", "What should an MLOps professional learn?")

    data =
      c.conn
      |> auth(c.user)
      |> post(~p"/api/askai/questions", request)
      |> json_response(200)
      |> Map.fetch!("data")

    assert data["answer_basis"] == "general_knowledge"
    assert data["retrieval_match"] == "related"
    assert Enum.any?(data["related_sources"], &(&1["source_id"] == devops.id))
    refute Enum.any?(data["related_sources"], &(&1["source_id"] in [hidden.id, elsewhere.id]))
    assert data["citations"] == []
  end

  test "related sources are reauthorized after general generation", c do
    devops =
      job!(c.org, c.employer, %{"title" => "DevOps Engineer", "requirements" => ["Docker"]})

    Application.put_env(:josjob_web, :askai_test_role_plan, %{
      role: "MLOps",
      search_terms: ["devops"],
      role_families: ["infrastructure"]
    })

    Application.put_env(:josjob_web, :askai_test_hook, fn ->
      Sources.query!("UPDATE jobs SET status = 'expired' WHERE id::text = $1", [devops.id])
    end)

    request = payload() |> Map.put("question", "MLOps")
    data = c.conn |> auth(c.user) |> post(~p"/api/askai/questions", request) |> json_response(409)
    assert data["error"] == "stale_context"
  end

  test "insufficient sourced evidence can use general advice without forwarding saved CV facts",
       c do
    {:ok, _} = JosjobJob.CurriculumVitae.save_for(c.user, %{"skills" => ["PrivateSkill"]})

    Application.put_env(:josjob_web, :askai_test_answer, fn question, evidence ->
      if question.knowledge_only do
        assert evidence == []

        %{
          status: "general_answer",
          answer: "General learning directions.",
          citation_ids: [],
          provider: "fixture",
          model: "fixture"
        }
      else
        assert Enum.any?(evidence, &(&1.kind == "my_profile"))

        %{
          status: "insufficient_context",
          answer: "",
          citation_ids: [],
          provider: "fixture",
          model: "fixture"
        }
      end
    end)

    data = ask(c, %{"mode" => "career", "job_id" => c.job.id, "include_my_cv" => true})["data"]
    assert data["answer_basis"] == "general_knowledge"
    assert data["cv_context"] == "not_used"
    assert data["citations"] == []
  end

  test "general knowledge cannot bypass inaccessible learning contexts or supply fabricated citations",
       c do
    Application.put_env(:josjob_web, :askai_test_answer, %{
      status: "general_answer",
      answer: "An invented fact [S99]",
      citation_ids: ["S99"],
      provider: "fixture",
      model: "fixture"
    })

    l = learning!(c, false)
    assert %{"error" => "not_found"} = ask(c, l.context, 404)

    assert ask(c, %{"mode" => "career", "job_id" => c.job.id})["data"]["status"] ==
             "insufficient_context"
  end

  test "new or revoked source access is denied before generation", c do
    l = learning!(c, false)
    index!(l.doc)
    assert %{"error" => "not_found"} = ask(c, l.context, 404)

    assert %{"error" => "not_found"} =
             ask(c, Map.put(l.context, "class_id", Ecto.UUID.generate()), 404)

    refute_receive {:evidence, _}
  end

  test "learning returns indexed passages and citations without inventing pages", c do
    l = learning!(c)
    index!(l.doc)
    data = ask(c, l.context)["data"]
    assert data["status"] == "answered"
    assert data["retrieval_method"] == "lexical"
    assert [%{"kind" => "document", "source_id" => id} = citation] = data["citations"]
    assert id == l.doc.id
    refute Map.has_key?(citation, "page")
    assert_receive {:evidence, [%{text: text}]}
    assert text =~ "atomic"
  end

  test "unindexed course signals indexing and excludes unrelated instructor documents", c do
    l = learning!(c)
    assert %{"error" => "indexing"} = ask(c, l.context, 409)

    personal =
      Document
      |> Ash.Changeset.for_create(:create, %{
        title: "Private library",
        url: "https://materials.example.test/private.txt",
        user_id: c.employer.id,
        organization_id: c.org.id,
        mime_type: "text/plain",
        description: "Private transactions secret"
      })
      |> Ash.create!(authorize?: false)

    index!(l.doc)
    data = ask(c, l.context)["data"]
    refute Enum.any?(data["citations"], &(&1["source_id"] == personal.id))
  end

  test "indexing is idempotent and replacing a document immediately invalidates old text", c do
    l = learning!(c)
    index!(l.doc)
    index!(l.doc)
    assert [%{"count" => 1}] = Sources.query!("SELECT count(*)::int FROM askai_source_versions")

    updated =
      l.doc
      |> Ash.Changeset.for_update(:update, %{description: "New transactions text"})
      |> Ash.update!(authorize?: false)

    assert [%{"active_version_id" => nil}] =
             Sources.query!("SELECT active_version_id FROM askai_sources")

    assert %{"error" => "indexing"} = ask(c, l.context, 409)
    # An old worker cannot publish its old text after the update.
    assert {:error, :stale_source} =
             Sources.store(l.doc, [%{ordinal: 0, content: "old", offset: 0}], [nil], "lexical:v1")

    index!(updated)

    assert [%{"content" => "New transactions text"}] =
             Sources.query!("SELECT content FROM askai_chunks")
  end

  test "deleting a document cascades all indexed text", c do
    l = learning!(c)
    index!(l.doc)
    Ash.destroy!(l.doc, authorize?: false)
    assert [%{"count" => 0}] = Sources.query!("SELECT count(*)::int FROM askai_chunks")
    assert [%{"count" => 0}] = Sources.query!("SELECT count(*)::int FROM askai_source_versions")
  end

  test "completed indexing does not suppress an immediate source reindex", c do
    l = learning!(c)
    index!(l.doc)

    [%{"id" => old_id}] =
      Sources.query!("SELECT id FROM oban_jobs WHERE args->>'document_id' = $1", [l.doc.id])

    Sources.query!(
      "UPDATE oban_jobs SET state = 'completed', completed_at = now() WHERE id = $1",
      [old_id]
    )

    assert {:ok, job} = Sources.requeue(l.doc)
    assert job.id != old_id
    assert job.state == "available"
    refute job.conflict?
  end

  test "a job closed while generation runs discards the answer", c do
    Application.put_env(:josjob_web, :askai_test_hook, fn ->
      c.job
      |> Ash.Changeset.for_update(:update, %{"status" => "expired"})
      |> Ash.update!(authorize?: false)
    end)

    assert %{"error" => "stale_context"} =
             ask(c, %{"mode" => "career", "job_id" => c.job.id}, 409)
  end

  test "revoking enrollment while generation runs discards the answer", c do
    l = learning!(c)
    index!(l.doc)

    Application.put_env(:josjob_web, :askai_test_hook, fn ->
      Sources.query!("DELETE FROM enrollments WHERE student_id::text = $1", [c.user.id])
    end)

    assert %{"error" => "stale_context"} = ask(c, l.context, 409)
  end

  test "source opening rechecks material access", c do
    l = learning!(c, false)

    assert c.conn
           |> auth(c.user)
           |> get(~p"/api/askai/sources/#{l.doc.id}", %{course_id: l.course.id})
           |> json_response(404)
  end

  test "non-course files cannot be submitted as learning context and unsupported material is explicit",
       c do
    l = learning!(c)

    unsupported =
      l.doc
      |> Ash.Changeset.for_update(:update, %{mime_type: "video/mp4"})
      |> Ash.update!(authorize?: false)

    assert {:ok, _} = Sources.ensure([unsupported])
    assert :ok = IndexDocument.index(unsupported)
    assert %{"error" => "unsupported_materials"} = ask(c, l.context, 422)

    assert %{"error" => "invalid_params"} =
             ask(c, Map.put(l.context, "source_ids", [l.doc.id]), 422)
  end

  test "unknown and missing inline citations are rejected" do
    evidence = [%{id: "S1"}]

    assert [] =
             JosjobWeb.Askai.validate_citations(
               %{status: "answered", answer: "Fact [S9]", citation_ids: ["S9"]},
               evidence
             )

    assert [] =
             JosjobWeb.Askai.validate_citations(
               %{status: "answered", answer: "Unsupported fact", citation_ids: ["S1"]},
               evidence
             )

    assert [%{id: "S1"}] =
             JosjobWeb.Askai.validate_citations(
               %{status: "answered", answer: "Fact [S1]", citation_ids: ["S1"]},
               evidence
             )
  end

  test "leases reject concurrent and conflicting requests and apply rate limits", c do
    id = Ecto.UUID.generate()
    assert {:ok, :ok} = JosjobRag.Askai.RequestLimit.acquire(c.user, id, "first")

    assert {:error, :request_in_progress} =
             JosjobRag.Askai.RequestLimit.acquire(c.user, id, "first")

    assert {:error, :idempotency_conflict} =
             JosjobRag.Askai.RequestLimit.acquire(c.user, id, "different")

    assert :ok = JosjobRag.Askai.RequestLimit.release(c.user, id)

    Sources.query!(
      "UPDATE askai_request_limits SET request_count = 10 WHERE user_id::text = $1",
      [c.user.id]
    )

    assert {:error, :rate_limited} =
             JosjobRag.Askai.RequestLimit.acquire(c.user, Ecto.UUID.generate(), "next")
  end

  test "course upload association is derived from teaching access, not client organization", c do
    l = learning!(c)

    params = %{
      title: "Course handout",
      url: "https://materials.example.test/handout.txt",
      mime_type: "text/plain",
      course_id: l.course.id,
      organization_id: Ecto.UUID.generate(),
      user_id: c.user.id
    }

    data =
      c.conn
      |> auth(c.employer)
      |> post(~p"/api/documents", params)
      |> json_response(201)
      |> Map.fetch!("data")

    assert data["course_id"] == l.course.id
    stored = JosjobDoc.Documents.get_document(data["id"])
    assert stored.user_id == c.employer.id
    assert stored.organization_id == c.org.id
    assert c.conn |> auth(c.user) |> post(~p"/api/documents", params) |> json_response(404)
  end

  test "provider failure returns only reauthorized source cards without a fabricated answer", c do
    Application.put_env(:josjob_web, :askai_answerer, JosjobAi.Askai.Answerer)
    data = ask(c, %{"mode" => "career", "job_id" => c.job.id}, 503)
    assert data["error"] == "provider_unavailable"
    assert [%{"kind" => "job", "source_id" => id}] = data["sources"]
    assert id == c.job.id
    refute Map.has_key?(data, "answer")
  end

  test "labelled bilingual evaluation retrieves evidence or rejects unavailable contexts", c do
    corpus =
      File.read!(Path.expand("../../../fixtures/askai_evaluation.json", __DIR__))
      |> Jason.decode!()

    assert Enum.sum(Enum.map(Map.values(corpus), &length/1)) == 60
    l = learning!(c)

    texts = %{
      "transactions" =>
        l.doc.description <>
          " Transactions provide isolation. Commit saves changes. Rollback cancels them. Transaksi atomik melakukan commit bersama.",
      "indexes" =>
        "A B-tree index speeds up lookup by locating matching entries. Indexes require maintenance on writes. Indeks mempercepat pencarian dengan biaya pemeliharaan.",
      "joins" =>
        "An inner join combines matching rows. A left join also includes unmatched left rows. A join condition compares keys. Join menggabungkan baris berdasarkan kondisi.",
      "backups" =>
        "A backup protects against lost data. Test the restore and recovery process before relying on backups. Cadangan melindungi data dan pemulihan cadangan perlu diuji."
    }

    docs =
      Map.new(texts, fn {key, text} ->
        doc =
          Document
          |> Ash.Changeset.for_create(:create, %{
            title: key,
            url: "https://materials.example.test/#{key}.txt",
            mime_type: "text/plain",
            description: text,
            course_id: l.course.id,
            user_id: c.employer.id,
            organization_id: c.org.id
          })
          |> Ash.create!(authorize?: false)

        index!(doc)
        {key, doc}
      end)

    index!(l.doc)

    learning_hits =
      Enum.count(corpus["learning"], fn entry ->
        assert {:ok, result} =
                 JosjobRag.Askai.LearningContext.load(c.user, l.context, entry["question"])

        expected = Map.fetch!(docs, entry["source"]).id
        Enum.any?(result.evidence, &(&1.source_id == expected))
      end)

    assert learning_hits >= 18

    {:ok, _} = JosjobJob.CurriculumVitae.save_for(c.user, %{"skills" => ["Elixir"]})

    for entry <- corpus["career"] do
      context = %{"mode" => "career", "job_id" => c.job.id, "include_my_cv" => entry["cv"]}

      assert {:ok, result} =
               JosjobRag.Askai.CareerContext.load(c.user, context, entry["question"])

      assert Enum.any?(result.evidence, &(&1.kind == "job" and &1.source_id == c.job.id))
      assert Enum.any?(result.evidence, &(&1.kind == "my_profile")) == entry["cv"]

      if entry["cv"] do
        job = Enum.find(result.evidence, &(&1.kind == "job"))
        assert Jason.decode!(job.text)["skill_comparison"]["missing_skills"] == ["SQL"]
      end
    end

    for entry <- corpus["insufficient"] do
      result =
        if entry["mode"] == "learning",
          do: JosjobRag.Askai.LearningContext.load(c.user, l.context, entry["question"]),
          else:
            JosjobRag.Askai.CareerContext.load(
              c.user,
              %{"mode" => "career", "filters" => %{"q" => "absent-xyz"}},
              entry["question"]
            )

      assert {:ok, %{evidence: []}} = result
    end

    stranger = user!()
    draft = job!(c.org, c.employer, %{"status" => "draft"})

    for entry <- corpus["unauthorized"] do
      result =
        if entry["mode"] == "learning",
          do: JosjobRag.Askai.LearningContext.load(stranger, l.context, entry["question"]),
          else:
            JosjobRag.Askai.CareerContext.load(
              c.employer,
              %{"mode" => "career", "job_id" => draft.id},
              entry["question"]
            )

      assert {:error, :not_found} = result
    end
  end
end
