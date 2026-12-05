defmodule SonimbusFiles.Attachments.FileFormat do
  @moduledoc "Identifies the formats accepted for attachment uploads."

  @media_types %{
    ".png" => "image/png",
    ".jpg" => "image/jpeg",
    ".jpeg" => "image/jpeg",
    ".webp" => "image/webp",
    ".pdf" => "application/pdf",
    ".txt" => "text/plain",
    ".csv" => "text/csv",
    ".docx" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    ".xlsx" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    ".pptx" => "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    ".odt" => "application/vnd.oasis.opendocument.text",
    ".ods" => "application/vnd.oasis.opendocument.spreadsheet",
    ".odp" => "application/vnd.oasis.opendocument.presentation",
    ".zip" => "application/zip"
  }

  @office_entries %{
    ".docx" => ~c"word/document.xml",
    ".xlsx" => ~c"xl/workbook.xml",
    ".pptx" => ~c"ppt/presentation.xml"
  }

  def media_type(filename, contents) do
    extension = filename |> Path.extname() |> String.downcase()

    with {:ok, media_type} <- Map.fetch(@media_types, extension),
         true <- matches_format?(extension, contents) do
      {:ok, media_type}
    else
      _unsupported -> {:error, :unsupported_file}
    end
  end

  defp matches_format?(".png", <<137, "PNG", 13, 10, 26, 10, _rest::binary>>), do: true

  defp matches_format?(extension, <<255, 216, 255, _rest::binary>>)
       when extension in [".jpg", ".jpeg"], do: true

  defp matches_format?(".webp", <<"RIFF", _length::32-little, "WEBP", _rest::binary>>), do: true
  defp matches_format?(".pdf", <<"%PDF-", _rest::binary>>), do: true

  defp matches_format?(extension, contents) when extension in [".txt", ".csv"] do
    String.valid?(contents) and not Regex.match?(~r/[\x00-\x08\x0B\x0C\x0E-\x1F]/, contents)
  end

  defp matches_format?(extension, <<"PK", _rest::binary>> = contents)
       when extension in [".zip", ".docx", ".xlsx", ".pptx", ".odt", ".ods", ".odp"] do
    case :zip.table(contents) do
      {:ok, entries} -> matches_archive?(extension, contents, entry_names(entries))
      {:error, _reason} -> false
    end
  end

  defp matches_format?(_extension, _contents), do: false

  defp entry_names(entries) do
    for {:zip_file, name, _info, _comment, _offset, _compressed_size} <- entries,
        into: MapSet.new(),
        do: name
  end

  defp matches_archive?(".zip", _contents, _names), do: true

  defp matches_archive?(extension, _contents, names)
       when is_map_key(@office_entries, extension) do
    MapSet.member?(names, ~c"[Content_Types].xml") and
      MapSet.member?(names, Map.fetch!(@office_entries, extension))
  end

  defp matches_archive?(extension, contents, names) do
    MapSet.member?(names, ~c"content.xml") and
      odf_media_type(contents) == Map.fetch!(@media_types, extension)
  end

  defp odf_media_type(
         <<"PK", 3, 4, _version::16, _flags::16, 0::16, _timestamp::32, _crc::32,
           compressed_size::32-little, size::32-little, 8::16-little, extra_size::16-little,
           "mimetype", _extra::binary-size(extra_size), media_type::binary-size(size),
           _rest::binary>>
       )
       when compressed_size == size,
       do: media_type

  defp odf_media_type(_contents), do: nil
end
