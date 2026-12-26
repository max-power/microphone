# frozen_string_literal: true

class Microphone
  # The one place ffmpeg gets run from.
  module FFmpeg
    # Reads its output as UTF-8, whatever the locale says.
    def self.popen(*arguments, loglevel: "error", encoding: Encoding::UTF_8, **options, &block)
      IO.popen([ "ffmpeg", "-hide_banner", "-loglevel", loglevel, *arguments, options ], external_encoding: encoding, &block)
    end
  end

  private_constant :FFmpeg
end
