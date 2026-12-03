# Homebrew recipe for AI Duo.
# It lives in a separate GitHub repo named "homebrew-tap", so people install with one line:
#   brew install vibevicky-hub/tap/ai-duo
# The app is built on the person's own Mac (about a minute), so macOS shows no
# "unidentified developer" warning and no Apple developer account is needed.
# make-release.sh fills in the version and sha256 for each new release.
class AiDuo < Formula
  desc "Two pixel pets show what Claude and ChatGPT are doing on your Mac"
  homepage "https://github.com/vibevicky-hub/ai-duo"
  url "https://github.com/vibevicky-hub/ai-duo/releases/download/v0.2.1/ai-duo-0.2.1.tar.gz"
  sha256 "407a091e13c8eea4b5b3819f05f69ea9999949dac33805c57bb66e4aeb62daaa"
  license "MIT"

  depends_on :macos

  def install
    system "./build.sh"
    prefix.install "build/AI Duo.app"
    (bin/"ai-duo").write <<~SH
      #!/bin/sh
      exec open "#{opt_prefix}/AI Duo.app" "$@"
    SH
  end

  def caveats
    <<~EOS
      Start AI Duo (it lives in the menu bar):
        ai-duo
    EOS
  end

  test do
    assert_path_exists prefix/"AI Duo.app/Contents/MacOS/TouchPets"
  end
end
