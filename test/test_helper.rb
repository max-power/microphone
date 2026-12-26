# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "microphone"

ENV["PATH"] = "#{File.expand_path("bin", __dir__)}:#{ENV["PATH"]}"

require "minitest/autorun"
require "tmpdir"
