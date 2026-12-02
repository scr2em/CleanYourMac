cask "cleanyourmac" do
  version "0.1.0-preview.4"
  sha256 "9e469a75aa1318dd58bbd996faa7c1022acc5bbed319bc83d5d8a380e8a01222"

  url "https://github.com/scr2em/CleanYourMac/releases/download/v#{version}/CleanYourMac-#{version}-universal.zip"
  name "CleanYourMac"
  desc "Find and review storage clutter, project dependencies, and orphan processes"
  homepage "https://github.com/scr2em/CleanYourMac"

  depends_on macos: :sonoma

  app "CleanYourMac.app"

  caveats <<~EOS
    This is an early preview. The app is not Apple notarized yet.
    Scans are read-only; cleanup requires selecting items and reviewing an action.
  EOS
end
