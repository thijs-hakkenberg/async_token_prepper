defmodule AsyncTokenPrepper.LLM.Client do
  @moduledoc """
  Ollama chat-completion client over its OpenAI-compatible endpoint.

  Implements `AsyncTokenPrepper.LLM.Provider` and bakes in the harness gotcha
  defenses so callers never have to:

    * `total_tokens == 0` ⇒ the model never ran (the request short-circuited);
      returned as `{:error, :model_did_not_run}`, not an empty completion.
    * `completion_tokens == max_tokens` (or a `length` finish reason) ⇒ the
      output was truncated mid-generation; surfaced as `truncated?: true`.

  It does not require the model to emit tool-calls (local GGUF models rarely do
  reliably); the caller parses JSON out of the returned content instead.

  Emits `[:atp, :llm, :request, :stop]` telemetry with the token counts so silent
  degradation is observable.
  """

  @behaviour AsyncTokenPrepper.LLM.Provider

  alias AsyncTokenPrepper.LLM.Completion

  @impl true
  def chat(messages, opts \\ []) do
    base_url = opts[:base_url] || provider_cfg()[:base_url]
    model = opts[:model] || provider_cfg()[:model]
    max_tokens = opts[:max_tokens] || query_cfg()[:max_tokens] || 1024
    temperature = opts[:temperature] || query_cfg()[:temperature] || 0.0

    body = %{
      model: model,
      messages: messages,
      temperature: temperature,
      max_tokens: max_tokens,
      stream: false
    }

    url = String.trim_trailing(base_url, "/") <> "/chat/completions"

    # Local 12B models take 1-3 min/call on Apple Silicon; Req's 15s default is
    # far too short. Default generous, overridable per-call and via config.
    timeout = opts[:receive_timeout] || query_cfg()[:receive_timeout] || 300_000
    req_opts = [receive_timeout: timeout] ++ Keyword.take(opts, [:finch, :plug, :retry])

    case Req.post([url: url, json: body] ++ req_opts) do
      {:ok, %Req.Response{status: 200, body: resp}} ->
        interpret(resp, model, max_tokens)

      {:ok, %Req.Response{status: status, body: resp}} ->
        {:error, {:http_status, status, resp}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Turn a decoded OpenAI-shape response into a Completion, applying the gotcha
  # rules. Works whether `body` is already a map (JSON-decoded by Req).
  defp interpret(resp, model, max_tokens) when is_map(resp) do
    usage = resp["usage"] || %{}
    prompt = int(usage["prompt_tokens"])
    completion = int(usage["completion_tokens"])

    choice = resp |> Map.get("choices", []) |> List.first() || %{}
    content = get_in(choice, ["message", "content"]) || ""
    finish = choice["finish_reason"]

    result = %Completion{
      content: content,
      model: model,
      prompt_tokens: prompt,
      completion_tokens: completion,
      truncated?: truncated?(finish, completion, max_tokens)
    }

    emit_telemetry(result)

    if Completion.total_tokens(result) == 0 do
      {:error, :model_did_not_run}
    else
      {:ok, result}
    end
  end

  defp interpret(other, _model, _max), do: {:error, {:unexpected_body, other}}

  # Truncation signature: an explicit `length` finish reason, or completion
  # tokens pinned exactly at the ceiling.
  defp truncated?("length", _c, _max), do: true
  defp truncated?(_finish, c, max) when c >= max and max > 0, do: true
  defp truncated?(_finish, _c, _max), do: false

  defp emit_telemetry(%Completion{} = c) do
    :telemetry.execute(
      [:atp, :llm, :request, :stop],
      %{
        prompt_tokens: c.prompt_tokens,
        completion_tokens: c.completion_tokens,
        truncated: c.truncated?,
        duration: 0
      },
      %{model: c.model}
    )
  end

  defp provider_cfg, do: config()[:llm_provider] || %{}
  defp query_cfg, do: config()[:query] || %{}

  # Prefer the normalized config held by Config.Store (which fills the model,
  # endpoint, and timeout defaults). Fall back to raw app env when the Store
  # isn't running (e.g. a bare `mix run` without the app started).
  defp config do
    if Process.whereis(AsyncTokenPrepper.Config.Store) do
      AsyncTokenPrepper.Config.Store.all()
    else
      Application.get_all_env(:async_token_prepper) |> Map.new()
    end
  rescue
    _ -> Application.get_all_env(:async_token_prepper) |> Map.new()
  end

  defp int(nil), do: 0
  defp int(n) when is_integer(n), do: n
  defp int(_), do: 0
end
