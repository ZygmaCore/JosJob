defmodule JosjobAi.Askai.AnswererTest do
  use ExUnit.Case, async: false
  alias JosjobAi.Askai.Answerer

  setup do
    original = Application.get_env(:josjob_ai, :askai)
    on_exit(fn -> Application.put_env(:josjob_ai, :askai, original) end)
    :ok
  end

  test "Gemini receives only bounded evidence and returns actual model provenance" do
    Application.put_env(:josjob_ai, :askai, api_key: "test", model: "fixture")

    http = fn url, opts ->
      assert url =~ "fixture:generateContent"
      assert opts[:retry] == false
      assert opts[:redirect] == false
      assert opts[:json].generationConfig.maxOutputTokens == 2000
      assert opts[:json].systemInstruction.parts != []
      [message] = opts[:json].contents
      [%{text: text}] = message.parts
      refute text =~ "private-server-route"

      {:ok,
       %{
         status: 200,
         body: %{
           "modelVersion" => "actual-model",
           "candidates" => [
             %{
               "content" => %{
                 "parts" => [
                   %{
                     "text" =>
                       Jason.encode!(%{
                         status: "answered",
                         answer: "A fact [S1]",
                         citations: ["S1"]
                       })
                   }
                 ]
               }
             }
           ]
         }
       }}
    end

    assert {:ok, %{provider: "gemini", model: "actual-model"}} =
             Answerer.generate(
               "Explain",
               [%{id: "S1", title: "Guide", text: "A fact", route: "private-server-route"}],
               http: http
             )
  end

  test "generation falls back to configured backend router without inventing provenance" do
    Application.put_env(:josjob_ai, :askai,
      api_key: "test",
      router_url: "http://127.0.0.1:20128/v1",
      router_model: "fallback"
    )

    http = fn url, _opts ->
      if String.contains?(url, "generateContent") do
        {:ok, %{status: 429, body: %{}}}
      else
        assert url == "http://127.0.0.1:20128/v1/chat/completions"

        {:ok,
         %{
           status: 200,
           body: %{
             "model" => "actual-fallback",
             "choices" => [
               %{
                 "message" => %{
                   "content" =>
                     Jason.encode!(%{status: "insufficient_context", answer: "", citations: []})
                 }
               }
             ]
           }
         }}
      end
    end

    assert {:ok, %{provider: "9router", model: "actual-fallback"}} =
             Answerer.generate("Question", [], http: http)
  end

  test "unconfigured providers never make a network request" do
    Application.put_env(:josjob_ai, :askai, [])

    assert {:error, :provider_unavailable} =
             Answerer.generate("Question", [], http: fn _, _ -> flunk("unexpected HTTP") end)
  end

  test "NVIDIA selection uses only NVIDIA and preserves actual provider provenance" do
    Application.put_env(:josjob_ai, :askai,
      provider: :nvidia,
      nvidia_key: "test-nvidia-key",
      nvidia_model: "meta/llama-3.3-70b-instruct",
      api_key: "unused-gemini-key"
    )

    http = fn url, opts ->
      assert url == "https://integrate.api.nvidia.com/v1/chat/completions"
      assert opts[:headers] == [{"authorization", "Bearer test-nvidia-key"}]
      assert opts[:receive_timeout] == 20_000
      assert opts[:json].model == "meta/llama-3.3-70b-instruct"
      assert opts[:json].response_format.type == "json_schema"
      assert opts[:json].chat_template_kwargs.enable_thinking == false
      assert opts[:json].stream == false

      {:ok,
       %{
         status: 200,
         body: %{
           "model" => "actual-nvidia-model",
           "choices" => [
             %{
               "message" => %{
                 "content" =>
                   Jason.encode!(%{
                     status: "answered",
                     answer: "A sourced fact [S1]",
                     citations: ["S1"]
                   })
               }
             }
           ]
         }
       }}
    end

    assert {:ok, %{provider: "nvidia", model: "actual-nvidia-model"}} =
             Answerer.generate("Question", [%{id: "S1", title: "Guide", text: "A sourced fact"}],
               http: http
             )
  end

  test "NVIDIA authentication failure cannot silently use another configured provider" do
    Application.put_env(:josjob_ai, :askai,
      provider: :nvidia,
      nvidia_key: "test",
      api_key: "unused"
    )

    assert {:error, :provider_unavailable} =
             Answerer.generate("Question", [],
               http: fn url, _ ->
                 assert url == "https://integrate.api.nvidia.com/v1/chat/completions"
                 {:ok, %{status: 401, body: %{}}}
               end
             )
  end

  test "NVIDIA can ask for missing information without inventing evidence" do
    Application.put_env(:josjob_ai, :askai, provider: :nvidia, nvidia_key: "test")

    http = fn _, opts ->
      assert "needs_clarification" in opts[:json].response_format.json_schema.schema.properties.status.enum

      content =
        Jason.encode!(%{
          status: "needs_clarification",
          answer: "Which role would you like to explore?",
          citations: []
        })

      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}}]}}}
    end

    assert {:ok, %{status: "needs_clarification", citation_ids: []}} =
             Answerer.generate(%{message: "What skills should I learn?", selected_job: false}, [],
               http: http
             )
  end

  test "role planning returns bounded aliases and known family tags without forcing unknown roles" do
    Application.put_env(:josjob_ai, :askai, provider: :nvidia, nvidia_key: "test")

    http = fn _, opts ->
      assert opts[:receive_timeout] == 6_000
      assert opts[:json].max_tokens == 400

      assert opts[:json].response_format.json_schema.schema.required == [
               "role",
               "search_terms",
               "role_families"
             ]

      content =
        Jason.encode!(%{
          role: "marine biologist",
          search_terms: ["marine biology"],
          role_families: []
        })

      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}}]}}}
    end

    assert {:ok, %{role: "marine biologist", role_families: []}} =
             Answerer.plan_role(%{latest_message: "marine biologist"}, http: http)

    bad = fn _, _ ->
      content =
        Jason.encode!(%{
          role: "unknown",
          search_terms: ["unknown"],
          role_families: ["invented-family"]
        })

      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}}]}}}
    end

    assert {:error, :invalid_plan} = Answerer.plan_role("unknown", http: bad)
  end

  test "general career knowledge has a distinct response status and no invented citations" do
    Application.put_env(:josjob_ai, :askai, provider: :nvidia, nvidia_key: "test")

    http = fn _, opts ->
      assert "general_answer" in opts[:json].response_format.json_schema.schema.properties.status.enum
      refute "answered" in opts[:json].response_format.json_schema.schema.properties.status.enum
      assert hd(opts[:json].messages).content =~ "GENERAL AI GUIDANCE"

      content =
        Jason.encode!(%{
          status: "general_answer",
          answer: "Study ecology and research methods.",
          citations: []
        })

      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}}]}}}
    end

    question = %{mode: "career", knowledge_only: true, allow_general_knowledge: true}

    assert {:ok, %{status: "general_answer", citation_ids: []}} =
             Answerer.generate(question, [], http: http)
  end

  test "malformed and oversized generated content is rejected" do
    Application.put_env(:josjob_ai, :askai, api_key: "test")

    for text <- [
          "unstructured response",
          Jason.encode!(%{
            status: "answered",
            answer: String.duplicate("x", 6001),
            citations: ["S1"]
          })
        ] do
      http = fn _, _ ->
        {:ok,
         %{
           status: 200,
           body: %{"candidates" => [%{"content" => %{"parts" => [%{"text" => text}]}}]}
         }}
      end

      assert {:error, :provider_unavailable} = Answerer.generate("Question", [], http: http)
    end
  end
end
