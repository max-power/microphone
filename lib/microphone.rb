# frozen_string_literal: true

require_relative "microphone/version"
require_relative "microphone/ffmpeg"
require_relative "microphone/recording"

# Records from a Mac's microphones through ffmpeg's avfoundation input.
#
#   Microphone.all.map(&:name)            # => ["MacBook Pro Microphone", "AirPods"]
#   mic = Microphone.default              # or Microphone.find("airpods")
#
#   mic.record "memo.wav", duration: 5    # blocks for 5 seconds
#   mic.record("memo.m4a") { gets }       # records while the block runs
#
#   recording = mic.record("memo.wav")    # records until you say so
#   recording.stop                        # => "/full/path/memo.wav"
#   recording.play
#
#   mic.stream { |pcm| socket.write pcm } # 16-bit little-endian mono, until you break
#
class Microphone
  Error = Class.new(StandardError)

  attr_reader :name

  class << self
    def all
      device_listing.lines
        .drop_while { |line| !line.include?("AVFoundation audio devices:") }.drop(1)
        .filter_map { |line| new($2, device: $1) if line =~ /\[(\d+)\] (.+?)(?:\s+\[uid:.*\])?$/ } # Newer ffmpeg adds a uid
    end

    def default
      new "Default", device: "default"
    end

    def find(name)
      all.find { |microphone| microphone.name.downcase.include?(name.downcase) } or
        raise Error, "No microphone matching #{name.inspect}"
    end

    private

    # ffmpeg always exits non-zero here, since listing devices opens no input.
    def device_listing
      FFmpeg.popen("-f", "avfoundation", "-list_devices", "true", "-i", "", loglevel: "info", err: %i[ child out ], &:read).scrub
    end
  end

  def initialize(name, device:)
    @name, @device = name, device
  end

  # The extension picks the format. Overwrites an existing file.
  def record(path, duration: nil, rate: 48_000)
    recording = Recording.new(path, input: input, rate: rate, duration: duration)

    if block_given?
      begin
        yield recording
      ensure
        recording.stop
      end
    elsif duration
      recording.wait
    end

    recording
  end

  # Yields raw PCM in chunks of +interval+ seconds.
  def stream(rate: 16_000, interval: 0.1)
    chunk_size = (rate * interval).round * 2

    # ffmpeg's complaints get their own pipe, kept apart from the audio.
    log, err = IO.pipe(Encoding::UTF_8)
    errors = Thread.new { log.read }

    FFmpeg.popen("-nostdin", *input, "-ac", "1", "-ar", rate.to_s, "-f", "s16le", "-flush_packets", "1", "pipe:1", encoding: Encoding::BINARY, err: err) do |io|
      err.close

      while chunk = io.read(chunk_size)
        yield chunk
      end
    ensure
      Process.kill :KILL, io.pid unless io.eof? # Caller broke out early
    end

    unless $?.success?
      message = errors.value.scrub.strip
      raise Error, message.empty? ? "ffmpeg stopped streaming from #{name}" : message
    end
  ensure
    err&.close
    errors&.join
    log&.close
  end

  private

  def input
    [ "-f", "avfoundation", "-i", ":#{@device}" ]
  end
end
