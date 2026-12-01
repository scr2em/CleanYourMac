cask "cleanyourmac" do
  version "0.1.0-preview.3"
  sha256 "7b6ac86ab8f397f3f9dfe9bb0262d80241717a4878c1dc650ee85cd463201279"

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
