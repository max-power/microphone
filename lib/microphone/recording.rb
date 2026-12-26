# frozen_string_literal: true

class Microphone
  # An ffmpeg process writing what a microphone hears to a file.
  class Recording
    attr_reader :path

    # Recordings that have yet to be stopped or waited for.
    @active = []

    class << self
      attr_reader :active

      # Stops them all, even if some turn out to have failed.
      def stop_all
        failures = active.dup.filter_map do |recording|
          recording.stop
          nil
        rescue Error => error
          error
        end

        raise failures.first if failures.any?
      end
    end

    # In its own process group ffmpeg doesn't see Ctrl-C, so we finish the
    # files, and never leave the microphone on after Ruby exits.
    at_exit { stop_all }

    # Returns once audio is flowing, so nothing said afterwards is clipped.
    def initialize(path, input:, rate:, duration: nil)
      @path = File.expand_path(path)

      @ffmpeg = FFmpeg.popen("-progress", "pipe:1", "-stats_period", "0.1", *input,
        *([ "-t", duration.to_s ] if duration), "-ac", "1", "-ar", rate.to_s, "-y", @path,
        err: %i[ child out ], in: IO::NULL, pgroup: true)

      self.class.active << self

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
        self.class.active.delete(self)
        @failure = errors.empty? ? "ffmpeg failed" : errors unless finished?
      end

      raise Error, @failure if @failure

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
