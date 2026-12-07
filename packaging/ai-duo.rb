# Homebrew recipe for AI Duo.
# It lives in a separate GitHub repo named "homebrew-tap", so people install with one line:
#   brew install vibevicky-hub/tap/ai-duo
# The app is built on the person's own Mac (about a minute), so macOS shows no
# "unidentified developer" warning and no Apple developer account is needed.
# make-release.sh fills in the version and sha256 for each new release.
class AiDuo < Formula
  desc "Two pixel pets show what Claude and ChatGPT are doing on your Mac"
  homepage "https://github.com/vibevicky-hub/ai-duo"
  url "https://github.com/vibevicky-hub/ai-duo/releases/download/v0.2.10/ai-duo-0.2.10.tar.gz"
  sha256 "7dc2fec156967b104bd6d9019249af3ff50d179860ceda12c91f5fcb44dfe13c"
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
      On its first start it asks, in one window, for everything it needs:
      the Claude and Codex connections, the Accessibility permission and opening at login.
      After that it comes back by itself after a restart.
    EOS
  end

  test do
    assert_path_exists prefix/"AI Duo.app/Contents/MacOS/TouchPets"
  end
end
