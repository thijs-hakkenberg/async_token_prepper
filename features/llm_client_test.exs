defmodule AsyncTokenPrepper.Features.LLMClientTest do
  use Cabbage.Feature, async: false, file: "llm_client.feature"

  import Mox

  alias AsyncTokenPrepper.LLM.{Client, Completion, HealthGate, ProviderMock}

  setup :set_mox_from_context
  setup :verify_on_exit!

  # --- fake Ollama (Bypass) setup ---

  defp fake_ollama(state, body) do
    bypass = Bypass.open()

    Bypass.expect(bypass, "POST", "/chat/completions", fn conn ->
      conn
      |> Plug.Conn.put_resp_header("content-type", "application/json")
      |> Plug.Conn.resp(200, Jason.encode!(body))
    end)

    base_url = "http://localhost:#{bypass.port}"
    {:ok, state |> Map.put(:bypass, bypass) |> Map.put(:base_url, base_url)}
  end

  defp completion_body(content, prompt, completion, finish \\ "stop") do
    %{
      "choices" => [%{"message" => %{"role" => "assistant", "content" => content}, "finish_reason" => finish}],
      "usage" => %{"prompt_tokens" => prompt, "completion_tokens" => completion}
    }
  end

  defgiven ~r/^a fake Ollama that returns a normal completion$/, _m, state do
    fake_ollama(state, completion_body("hello there", 10, 5))
  end

  defgiven ~r/^a fake Ollama that returns a zero-token response$/, _m, state do
    fake_ollama(state, completion_body("", 0, 0))
  end

  defgiven ~r/^a fake Ollama that returns completion tokens equal to the max$/, _m, state do
    fake_ollama(state, completion_body("truncated...", 10, 64))
  end

  defgiven ~r/^a fake Ollama that returns a length finish reason$/, _m, state do
    fake_ollama(state, completion_body("partial", 10, 5, "length"))
  end

  # --- client requests ---

  defwhen ~r/^the client sends a chat request$/, _m, state do
    result = Client.chat([%{role: "user", content: "hi"}], base_url: state.base_url)
    {:ok, Map.put(state, :result, result)}
  end

  defwhen ~r/^the client sends a chat request with max tokens (?<max>\d+)$/, %{max: max}, state do
    result =
      Client.chat([%{role: "user", content: "hi"}],
        base_url: state.base_url,
        max_tokens: String.to_integer(max)
      )

    {:ok, Map.put(state, :result, result)}
  end

  defthen ~r/^the client returns a completion$/, _m, state do
    assert {:ok, %Completion{}} = state.result
    {:ok, state}
  end

  defthen ~r/^the completion content is not empty$/, _m, state do
    {:ok, %Completion{content: c}} = state.result
    assert c != ""
    {:ok, state}
  end

  defthen ~r/^the completion is not truncated$/, _m, state do
    {:ok, %Completion{truncated?: t}} = state.result
    refute t
    {:ok, state}
  end

  defthen ~r/^the completion is truncated$/, _m, state do
    {:ok, %Completion{truncated?: t}} = state.result
    assert t
    {:ok, state}
  end

  defthen ~r/^the client returns a model-did-not-run error$/, _m, state do
    assert state.result == {:error, :model_did_not_run}
    {:ok, state}
  end

  # --- health gate ---

  defgiven ~r/^a health gate whose model errors$/, _m, state do
    stub(ProviderMock, :chat, fn _msgs, _opts -> {:error, :boom} end)
    {:ok, pid} = HealthGate.start_link(name: :hg_test, provider: ProviderMock)
    allow(ProviderMock, self(), pid)
    {:ok, Map.put(state, :gate, pid)}
  end

  defgiven ~r/^a health gate whose model returns valid content$/, _m, state do
    stub(ProviderMock, :chat, fn _msgs, _opts ->
      {:ok, %Completion{content: ~s({"ok":true}), model: "t", prompt_tokens: 5, completion_tokens: 5, truncated?: false}}
    end)

    {:ok, pid} = HealthGate.start_link(name: :hg_test, provider: ProviderMock)
    allow(ProviderMock, self(), pid)
    {:ok, Map.put(state, :gate, pid)}
  end

  defwhen ~r/^the health probe runs$/, _m, state do
    {:ok, Map.put(state, :health, HealthGate.probe(state.gate))}
  end

  defthen ~r/^the health status is (?<status>\w+)$/, %{status: status}, state do
    assert state.health == String.to_existing_atom(status)
    {:ok, state}
  end
end
