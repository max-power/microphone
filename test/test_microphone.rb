# frozen_string_literal: true

require "test_helper"

class TestMicrophone < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @microphone = Microphone.default
    @unplugged = Microphone.new("Unplugged", device: "unplugged")
  end

  def teardown
    FileUtils.remove_entry @dir
  end

  def test_that_it_has_a_version_number
    refute_nil ::Microphone::VERSION
  end

  def test_all_lists_audio_devices_only
    assert_equal [ "MacBook Pro Microphone", "Kevin’s AirPods" ], Microphone.all.map(&:name)
  end

  def test_find
    assert_equal "Kevin’s AirPods", Microphone.find("airpods").name
    assert_raises(Microphone::Error) { Microphone.find("gramophone") }
  end

  def test_names_survive_a_non_utf8_locale
    with_external_encoding Encoding::US_ASCII do
      assert_equal "Kevin’s AirPods", Microphone.find("kevin’s").name
    end
  end

  def test_record_errors_survive_a_non_utf8_locale
    with_external_encoding Encoding::US_ASCII do
      error = assert_raises(Microphone::Error) { @microphone.record(path("missing-é/memo.wav")) }
      assert_match "missing-é", error.message
    end
  end

  def test_record_for_a_duration
    recording = @microphone.record(path("memo.wav"), duration: 1)

    refute recording.recording?
    assert_in_delta 1, seconds(recording), 0.05
  end

  def test_record_while_block_runs
    recording = @microphone.record(path("memo.m4a")) { sleep 1 }

    refute recording.recording?
    assert_operator seconds(recording), :>, 0.7
  end

  def test_record_finishes_the_file_when_block_raises
    recording = nil

    assert_raises(RuntimeError) do
      @microphone.record(path("memo.wav")) { |r| recording = r; sleep 1; raise "Oops" }
    end

    assert_operator seconds(recording), :>, 0.7
  end

  def test_record_until_stopped
    recording = @microphone.record(path("memo.wav"))
    assert recording.recording?

    sleep 1
    assert_equal path("memo.wav"), recording.stop
    refute recording.recording?
    assert_operator seconds(recording), :>, 0.7
  end

  def test_stop_after_recording_ended_by_itself
    recording = @microphone.record(path("memo.wav"), duration: 0.5) { sleep 1.5 }

    assert_in_delta 0.5, seconds(recording), 0.05
    assert_equal recording.path, recording.stop
  end

  def test_record_raises_with_message_from_ffmpeg
    error = assert_raises(Microphone::Error) { @unplugged.record(path("memo.wav")) }
    assert_match "No such file", error.message
  end

  def test_play
    recording = @microphone.record(path("memo.wav"), duration: 0.5)

    assert_equal recording.path, recording.play
    assert_path_exists "#{recording.path}.played"
  end

  def test_play_raises_while_recording
    @microphone.record(path("memo.wav")) do |recording|
      assert_raises(Microphone::Error) { recording.play }
    end
  end

  def test_play_raises_when_file_is_gone
    recording = @microphone.record(path("memo.wav"), duration: 0.5)
    File.delete recording.path

    assert_raises(Microphone::Error) { recording.play }
  end

  def test_stream_yields_even_chunks_until_break
    chunks = []
    @microphone.stream { |pcm| chunks << pcm; break if chunks.size == 5 }

    assert_equal [ 3200 ] * 5, chunks.map(&:bytesize)
  end

  def test_stream_raises_when_ffmpeg_fails
    error = assert_raises(Microphone::Error) { @unplugged.stream { } }
    assert_match "No such file", error.message
  end

  def test_failed_recording_keeps_raising
    recording = @microphone.record(path("memo.wav"))
    Process.kill :KILL, recording.instance_variable_get(:@ffmpeg).pid

    2.times { assert_raises(Microphone::Error) { recording.stop } }
    assert_raises(Microphone::Error) { recording.wait }
  end

  def test_exit_finishes_every_recording_left_running
    script = <<~SCRIPT
      require "microphone"
      ARGV.each { |file| Microphone.default.record(file) }
      sleep 1
    SCRIPT
    files = [ path("one.m4a"), path("two.m4a") ]

    assert system(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e", script, *files)
    files.each { |file| assert_operator duration_of(file), :>, 0.7 }
  end

  def test_only_one_exit_hook_and_finished_recordings_are_released
    hooks = 0
    counter = TracePoint.new(:c_call) { |call| hooks += 1 if call.method_id == :at_exit }

    recordings = counter.enable { 2.times.map { @microphone.record(path("memo.wav"), duration: 0.3) } }

    assert_equal 0, hooks
    assert_empty Microphone::Recording.active & recordings
  end

  def test_one_failure_does_not_leave_other_recordings_running
    failing, working = @microphone.record(path("one.wav")), @microphone.record(path("two.wav"))
    Process.kill :KILL, failing.instance_variable_get(:@ffmpeg).pid

    assert_raises(Microphone::Error) { Microphone::Recording.stop_all }
    refute working.recording?
  end

  private

  def with_external_encoding(encoding)
    original, verbose = Encoding.default_external, $VERBOSE
    $VERBOSE = nil # Ruby warns about changing the default
    Encoding.default_external = encoding
    yield
  ensure
    Encoding.default_external = original
    $VERBOSE = verbose
  end

  def path(name)
    File.join(@dir, name)
  end

  def seconds(recording)
    duration_of recording.path
  end

  def duration_of(file)
    IO.popen([ "ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", file ], &:read).to_f
  end
end
