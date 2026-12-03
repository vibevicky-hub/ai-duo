# Homebrew recipe for AI Duo.
# It lives in a separate GitHub repo named "homebrew-tap", so people install with one line:
#   brew install vibevicky-hub/tap/ai-duo
# The app is built on the person's own Mac (about a minute), so macOS shows no
# "unidentified developer" warning and no Apple developer account is needed.
# make-release.sh fills in the version and sha256 for each new release.
class AiDuo < Formula
  desc "Two pixel pets show what Claude and ChatGPT are doing on your Mac"
  homepage "https://github.com/vibevicky-hub/ai-duo"
  url "https://github.com/vibevicky-hub/ai-duo/releases/download/v0.2/ai-duo-0.2.tar.gz"
  sha256 "51d85bdd8d24a9d87f881c85ecf9b9490236a2c0234a75311f8943a29e51840c"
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
