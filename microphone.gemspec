# frozen_string_literal: true

require_relative "lib/microphone/version"

Gem::Specification.new do |spec|
  spec.name = "microphone"
  spec.version = Microphone::VERSION
  spec.authors = ["Kevin Melchert"]
  spec.email = ["kevin.melchert@gmail.com"]

  spec.summary = "Record and stream audio from a Mac's microphones."
  spec.description = "A small Ruby wrapper around ffmpeg's avfoundation input for listing microphones, recording to a file, and streaming raw PCM on macOS."
  spec.homepage = "https://github.com/max-power/microphone"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3.0"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir["lib/**/*.rb", "sig/**/*.rbs", "README.md", "LICENSE.txt", base: __dir__]
  spec.require_paths = ["lib"]

  spec.requirements << "macOS"
  spec.requirements << "ffmpeg"
end
