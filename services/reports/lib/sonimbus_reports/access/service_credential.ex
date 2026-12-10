defmodule SonimbusReports.Access.ServiceCredential do
  @moduledoc "Loads an opaque service credential from a mounted file."

  def headers(path) do
    with {:ok, contents} <- File.read(path),
         "svc_" <> encoded = token <- String.trim(contents),
         {:ok, <<_::binary-size(32)>> = bytes} <- Base.url_decode64(encoded, padding: false),
         ^encoded <- Base.url_encode64(bytes, padding: false) do
      {:ok, [{~c"authorization", String.to_charlist("Bearer " <> token)}]}
    else
      _ -> {:error, :unavailable}
    end
  end
end
