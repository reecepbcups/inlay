# Template. release.sh fills in the version and checksum.
class Inlay < Formula
  desc "Real macOS terminal that lives in your desktop"
  homepage "https://github.com/reecepbcups/inlay"
  url "https://github.com/reecepbcups/inlay/releases/download/__VERSION__/Inlay-__VERSION__-macos-arm64.zip"
  version "__VERSION_NUMBER__"
  sha256 "__SHA256__"
  license "MIT"

  depends_on arch: :arm64
  depends_on macos: :ventura

  def install
    prefix.install "Inlay.app"
  end

  service do
    run opt_prefix/"Inlay.app/Contents/MacOS/Inlay"
    keep_alive true
    process_type :interactive
  end

  def caveats
    <<~EOS
      Start Inlay now and at every login:
        brew services start inlay
    EOS
  end

  test do
    assert_path_exists prefix/"Inlay.app/Contents/MacOS/Inlay"
  end
end
