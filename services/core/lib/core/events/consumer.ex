defmodule Core.Events.Consumer do
  use Broadway

  alias Broadway.Message
  alias Core.Events

  def start_link(opts) do
    Broadway.start_link(__MODULE__,
      name: Keyword.fetch!(opts, :name),
      producer: [module: Keyword.fetch!(opts, :producer), concurrency: 1],
      processors: [default: [concurrency: Keyword.get(opts, :concurrency, 2)]]
    )
  end

  @impl true
  def handle_message(_processor, %Message{data: body} = message, _context) do
    case Events.apply_body(body) do
      {:ok, _result} -> message
      {:error, reason} -> Message.failed(message, reason)
    end
  end
end
