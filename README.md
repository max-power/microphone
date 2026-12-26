# 🎙️ Microphone

`microphone` is a small Ruby gem for recording and streaming audio from a Mac's microphones. It wraps ffmpeg's `avfoundation` input and has no gem dependencies.

## Installation

You need macOS and ffmpeg:

```bash
brew install ffmpeg
bundle add microphone
```

macOS asks for microphone access for your terminal app the first time you record. If recordings are silent or fail, check System Settings → Privacy & Security → Microphone, then restart the terminal.

## Usage

```ruby
require "microphone"

Microphone.all.map(&:name)
# => ["MacBook Pro Microphone", "AirPods"]

microphone = Microphone.default
microphone = Microphone.find("airpods")
```

### Recording

```ruby
microphone.record "memo.wav", duration: 5     # blocks for 5 seconds
microphone.record("memo.m4a") { gets }        # records while the block runs

recording = microphone.record("memo.wav")     # records until you say so
recording.recording? # => true
recording.stop       # => "/full/path/memo.wav"
recording.play       # plays it back, blocks until it's over
```

The file extension picks the format. Recordings are mono at 48 kHz; pass `rate:` to change that. **An existing file is overwritten.**

`record` returns, or yields, once audio is flowing, so nothing said afterwards is clipped. Files are finished properly on Ctrl-C and when Ruby exits.

### Streaming

```ruby
microphone.stream(rate: 16_000, interval: 0.1) do |pcm|
  socket.write pcm
end
```

Yields raw 16-bit little-endian mono PCM in chunks of `interval` seconds, until you `break`.

### Errors

`Microphone::Error` is raised when no microphone matches, or when ffmpeg fails.

## Development

```bash
bin/setup
bundle exec rake test
```

The tests run real ffmpeg on a generated tone, so they need neither a Mac nor a microphone. Use `bin/console` for a local IRB session with the gem loaded.

## License

Released under the [MIT License](https://opensource.org/licenses/MIT).
