# frozen_string_literal: true

require_relative "microphone/version"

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

  FFMPEG = %w[ ffmpeg -hide_banner -loglevel error ]

  attr_reader :name

  class << self
    def all
      device_listing.lines
        .drop_while { |line| !line.include?("AVFoundation audio devices:") }.drop(1)
        .filter_map { |line| new($2, device: $1) if line =~ /\[(\d+)\] (.+)$/ }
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
        IO.popen([ "ffmpeg", "-hide_banner", "-f", "avfoundation", "-list_devices", "true", "-i", "", err: %i[ child out ] ], external_encoding: Encoding::UTF_8, &:read).scrub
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

    IO.popen([ *FFMPEG, "-nostdin", *input, "-ac", "1", "-ar", rate.to_s, "-f", "s16le", "-flush_packets", "1", "pipe:1" ], "rb") do |io|
      while chunk = io.read(chunk_size)
        yield chunk
      end
    ensure
      Process.kill :KILL, io.pid unless io.eof? # Caller broke out early
    end

    raise Error, "ffmpeg stopped streaming from #{name}" unless $?.success?
  end

  private
    def input
      [ "-f", "avfoundation", "-i", ":#{@device}" ]
    end

  class Recording
    attr_reader :path

    # Returns once audio is flowing, so nothing said afterwards is clipped.
    def initialize(path, input:, rate:, duration: nil)
      @path = File.expand_path(path)

      @ffmpeg = IO.popen([ *FFMPEG, "-progress", "pipe:1", "-stats_period", "0.1", *input,
        *([ "-t", duration.to_s ] if duration), "-ac", "1", "-ar", rate.to_s, "-y", @path, err: %i[ child out ], in: IO::NULL, pgroup: true ], external_encoding: Encoding::UTF_8)

      # In its own process group ffmpeg doesn't see Ctrl-C, so we finish the
      # file, and never leave the microphone on after Ruby exits.
      at_exit { stop if recording? }

      @started = Queue.new
      @reader = Thread.new { read_output }

      wait unless @started.pop
    end

    # Interrupts ffmpeg rather than killing it, so the file gets finalized.
    def stop
      if recording?
        @interrupted = true
        Process.kill :INT, @ffmpeg.pid
      end

      wait
    end

    def wait
      if recording?
        errors = @reader.value
        @ffmpeg.close
        raise Error, errors.empty? ? "ffmpeg failed" : errors unless finished?
      end

      path
    end

    # Plays the finished recording, and returns once it's over.
    def play
      raise Error, "Still recording" if recording?

      system("afplay", path) or raise Error, "Couldn't play #{path}"
      path
    end

    def recording?
      !@ffmpeg.closed?
    end

    private
      # ffmpeg exits with 255 after an interrupt, even though all went well.
      def finished?
        $?.success? || (@interrupted && $?.exitstatus == 255)
      end

      # Progress reports begin once audio is flowing. Keeps reading them so the
      # pipe never fills up, and returns whatever else ffmpeg had to say.
      def read_output
        errors = @ffmpeg.each_line.reject do |line|
          @started << true if line.start_with?("progress=") && @started.empty?
          line.scrub.match?(/\A\w+=/)
        end

        errors.join.strip
      ensure
        @started.close
      end
  end
end
