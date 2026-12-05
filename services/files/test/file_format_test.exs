defmodule SonimbusFiles.FileFormatTest do
  use ExUnit.Case, async: true

  alias SonimbusFiles.Attachments.FileFormat

  test "distinguishes Office packages by their archive entries" do
    {:ok, {_name, contents}} =
      :zip.create(
        ~c"document.zip",
        [{~c"[Content_Types].xml", "<Types/>"}, {~c"word/document.xml", "<document/>"}],
        [:memory]
      )

    assert {:ok, "application/zip"} = FileFormat.media_type("document.zip", contents)

    assert {:ok, "application/vnd.openxmlformats-officedocument.wordprocessingml.document"} =
             FileFormat.media_type("document.docx", contents)

    assert {:error, :unsupported_file} = FileFormat.media_type("document.xlsx", contents)
  end

  test "uses the OpenDocument package media type" do
    media_type = "application/vnd.oasis.opendocument.text"

    {:ok, {_name, contents}} =
      :zip.create(
        ~c"document.zip",
        [{~c"mimetype", media_type}, {~c"content.xml", "<document/>"}],
        [:memory, {:compress, []}]
      )

    assert {:ok, ^media_type} = FileFormat.media_type("document.odt", contents)
    assert {:error, :unsupported_file} = FileFormat.media_type("document.ods", contents)
  end
end
