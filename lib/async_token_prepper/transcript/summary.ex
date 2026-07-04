defmodule AsyncTokenPrepper.Transcript.Summary do
  @moduledoc """
  Advisory, LLM-generated summary of a session. Lossy and possibly inaccurate —
  this is NOT ground truth and is always rendered in a clearly-labelled section,
  physically separated from the deterministic `Facts`.

  Validated via an Ecto embedded changeset so a malformed or truncated model
  response is rejected (returns `:error`) rather than emitted half-formed.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key false
  embedded_schema do
    field(:session_intent, :string)
    field(:current_state, :string)
    field(:pending_tasks, {:array, :string}, default: [])

    embeds_many :decisions, Decision, primary_key: false do
      field(:decision, :string)
      field(:rationale, :string)
    end
  end

  @type t :: %__MODULE__{}

  @doc """
  Validate a decoded map (from LLM JSON) into a `Summary`, or return an error.
  `session_intent` and `current_state` are required; a summary with neither is
  useless as advice and is rejected.
  """
  @spec validate(map()) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def validate(attrs) when is_map(attrs) do
    %__MODULE__{}
    |> cast(attrs, [:session_intent, :current_state, :pending_tasks])
    |> cast_embed(:decisions, with: &decision_changeset/2)
    |> validate_required([:session_intent, :current_state])
    |> apply_action(:insert)
  end

  defp decision_changeset(schema, attrs) do
    schema
    |> cast(attrs, [:decision, :rationale])
    |> validate_required([:decision])
  end
end
