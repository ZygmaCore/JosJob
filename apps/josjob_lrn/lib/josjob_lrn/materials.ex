defmodule JosjobLrn.Materials do
  @moduledoc "Shared material admission and canonical course documents for authenticated learners."
  require Ash.Query
  alias JosjobLrn.Learning
  alias JosjobLrn.Learning.{Class, Enrollment}
  alias JosjobDoc.Documents.Document

  # Preserve the catalog's enrollment-existence semantics, including non-active records.
  def enrolled?(class_id, user_id) do
    Enrollment
    |> Ash.Query.filter(class_id == ^class_id and student_id == ^user_id)
    |> Ash.exists?(authorize?: false)
  end

  def access?(class, user) do
    class.instructor_id == user.id or enrolled?(class.id, user.id) or
      Josjob.Authz.can?(user, class.organization_id, "courses:manage")
  end

  def context(user, course_id, class_id \\ nil) do
    org_ids = user |> Josjob.Authz.member_orgs() |> Enum.map(& &1.id)

    with {:ok, course_id} <- Ecto.UUID.cast(course_id),
         course when not is_nil(course) <-
           Enum.find(Learning.visible_courses(org_ids), &(&1.id == course_id)),
         classes =
           Enum.filter(course.classes, &(course.is_public or &1.organization_id in org_ids)),
         admitted = Enum.filter(classes, &access?(&1, user)),
         true <- admitted != [],
         true <- is_nil(class_id) or Enum.any?(admitted, &(&1.id == class_id)) do
      {:ok, %{course: course, classes: admitted, documents: documents(course_id)}}
    else
      _ -> {:error, :not_found}
    end
  end

  # AskAI only ingests explicit course associations. An instructor's personal
  # library is not a corpus, even though legacy class responses also list it.
  def documents(course_id) do
    Document
    |> Ash.Query.filter(course_id == ^course_id)
    |> Ash.Query.sort(created_at: :desc)
    |> Ash.read!(authorize?: false)
  end

  def manage?(user, document) do
    document.user_id == user.id or
      Josjob.Authz.can?(user, document.organization_id, "courses:manage") or
      Class
      |> Ash.Query.filter(course_id == ^document.course_id and instructor_id == ^user.id)
      |> Ash.exists?(authorize?: false)
  end

  @doc "Derive a course upload's organization from an authorized teaching/management class."
  def upload_scope(user, course_id) do
    with {:ok, course_id} <- Ecto.UUID.cast(course_id),
         {:ok, %{is_active: true}} <-
           Ash.get(JosjobLrn.Learning.Course, course_id, authorize?: false) do
      class =
        Class
        |> Ash.Query.filter(course_id == ^course_id)
        |> Ash.Query.sort(id: :asc)
        |> Ash.read!(authorize?: false)
        |> Enum.find(
          &(&1.instructor_id == user.id or
              Josjob.Authz.can?(user, &1.organization_id, "courses:manage"))
        )

      if class, do: {:ok, {class.organization_id, course_id}}, else: {:error, :not_found}
    else
      _ -> {:error, :not_found}
    end
  end
end
