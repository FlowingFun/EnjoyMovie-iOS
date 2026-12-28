"""Create a simulator-only test target without signing or shipping fixtures."""
from pathlib import Path
from shutil import copy
import sys

work = Path(sys.argv[1])
project = work / "EnjoyMovie.xcodeproj"
tests = work / "ShelfTests"
tests.mkdir()
copy(Path(__file__).with_name("ShelfTaps.swift"), tests)

# Keep the release project and the regular gallery unchanged.
entry = work / "EnjoyMovie/EnjoyMovieApp.swift"
source = entry.read_text()
anchor = "let folder = URL.documentsDirectory"
assert anchor in source
entry.write_text(source.replace(anchor, '''if ProcessInfo.processInfo.environment["LANDSCAPE_TEST"] == "1" {
        app = Gallery.make("paused")
        return
    }
    if ProcessInfo.processInfo.environment["SHELF_TAPS"] == "1" {
        let session = Gallery.make("series")
        session.catalog.add([
            Film(["name":"样片甲", "kind":"剧集", "country":"国产", "pic":"art/5.webp"]),
            Film(["name":"样片乙", "kind":"剧集", "country":"日韩", "pic":"art/6.webp"])
        ])
        for film in Film.classics.prefix(4) {
            session.profile.set(film, "fav", film.card, session.now)
            session.profile.set(film, "recent", film.card, session.now)
        }
        app = session
        return
    }
    ''' + anchor))

# The favorites filter and the bottom tab both have the label 剧集.
browse = work / "EnjoyMovie/Browse.swift"
source = browse.read_text()
anchor = ".accessibilityAddTraits(filter == f ? .isSelected : [])"
assert source.count(anchor) == 1
browse.write_text(source.replace(anchor, anchor + '.accessibilityIdentifier(title + ".filter." + f)'))

# Navigating keeps each scroll tree alive, including identically named
# controls that XCTest can query even when that page cannot receive a tap.
cinema = work / "EnjoyMovie/Cinema.swift"
source = cinema.read_text()
anchor = ".accessibilityLabel(tabs[index])"
assert source.count(anchor) == 1
cinema.write_text(source.replace(anchor, anchor + '.accessibilityIdentifier("tab." + tabs[index])'))

pbx = project / "project.pbxproj"
s = pbx.read_text()
for key, suffix in [("targets = (A00000000000000000000005", "01"),
                    ("children = (A00000000000000000000006", "02"),
                    ("children = (A00000000000000000000007", "03")]:
    assert s.count(key) == 1
    s = s.replace(key, key + ",B000000000000000000000" + suffix)
objects = """
  B00000000000000000000001 = {
   isa = PBXNativeTarget;
   buildConfigurationList = B00000000000000000000004;
   buildPhases = (B00000000000000000000005,B00000000000000000000006);
   buildRules = ();
   dependencies = (B00000000000000000000007);
   fileSystemSynchronizedGroups = (B00000000000000000000002);
   name = ShelfTests;
   productName = ShelfTests;
   productReference = B00000000000000000000003;
   productType = "com.apple.product-type.bundle.ui-testing";
  };
  B00000000000000000000002 = { isa = PBXFileSystemSynchronizedRootGroup; path = ShelfTests; sourceTree = "<group>"; };
  B00000000000000000000003 = { isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = ShelfTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
  B00000000000000000000004 = { isa = XCConfigurationList; buildConfigurations = (B00000000000000000000008,B00000000000000000000009); defaultConfigurationName = Debug; };
  B00000000000000000000005 = { isa = PBXSourcesBuildPhase; files = (); buildActionMask = 2147483647; runOnlyForDeploymentPostprocessing = 0; };
  B00000000000000000000006 = { isa = PBXFrameworksBuildPhase; files = (); buildActionMask = 2147483647; runOnlyForDeploymentPostprocessing = 0; };
  B00000000000000000000007 = { isa = PBXTargetDependency; target = A00000000000000000000005; };
"""
for i, config in enumerate(["Debug", "Release"], 8):
    objects += f"""
  B0000000000000000000000{i} = {{ isa = XCBuildConfiguration; name = {config}; buildSettings = {{
    GENERATE_INFOPLIST_FILE = YES;
    PRODUCT_BUNDLE_IDENTIFIER = app.enjoymovie.ios.ShelfTests;
    PRODUCT_NAME = "$(TARGET_NAME)";
    SWIFT_VERSION = 5.0;
    TARGETED_DEVICE_FAMILY = "1,2";
    TEST_TARGET_NAME = EnjoyMovie;
  }}; }};
"""
pbx.write_text(s.replace("objects = {", "objects = {" + objects))
schemes = project / "xcshareddata/xcschemes"
schemes.mkdir(exist_ok=True, parents=True)
app = '<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="A00000000000000000000005" BuildableName="EnjoyMovie.app" BlueprintName="EnjoyMovie" ReferencedContainer="container:EnjoyMovie.xcodeproj"/>'
test = '<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="B00000000000000000000001" BuildableName="ShelfTests.xctest" BlueprintName="ShelfTests" ReferencedContainer="container:EnjoyMovie.xcodeproj"/>'
(schemes/"ShelfTests.xcscheme").write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme version="1.7">
 <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
  <BuildActionEntries>
   <BuildActionEntry buildForTesting="YES" buildForRunning="YES">{app}</BuildActionEntry>
   <BuildActionEntry buildForTesting="YES">{test}</BuildActionEntry>
  </BuildActionEntries>
 </BuildAction>
 <TestAction buildConfiguration="Debug" shouldUseLaunchSchemeArgsEnv="YES">
  <Testables><TestableReference skipped="NO">{test}</TestableReference></Testables>
  <MacroExpansion>{app}</MacroExpansion>
 </TestAction>
</Scheme>
""")

# Use an uncropped widescreen test frame to make fit vs fill observable.
watch = work / "EnjoyMovie/Watch.swift"
source = watch.read_text()
anchor = 'if Gallery.screen == "paused" || model.busy || !model.error.isEmpty {'
assert anchor in source
watch.write_text(source.replace(anchor, '''if Gallery.screen == "paused" && full {
                        GeometryReader { proxy in
                            Image(uiImage: UIImage(named: "scene23")!).resizable()
                                .aspectRatio(contentMode: fill ? .fill : .fit)
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .clipped()
                        }.background(.black)
                    } else ''' + anchor))

# Silent, synthetic H.264 grid. Exercise the actual queue, time observer and
# transport actions without streaming or shipping a test asset in the release.
copy(Path(__file__).with_name("grid.mp4"), work / "EnjoyMovie")
anchor = "let folder = URL.documentsDirectory"
assert anchor in entry.read_text()
entry.write_text(entry.read_text().replace(anchor, '''if ProcessInfo.processInfo.environment["PLAYER_TEST"] == "1" {
        app = Gallery.make("episodes")
        Gallery.screen = "local-player"
        return
    }
    ''' + anchor))
source = watch.read_text()
assert "Gallery.simulate(model,film)" in source
source = source.replace("private weak var session: Session?", "weak var session: Session?")
source = source.replace("Gallery.simulate(model,film)", '''Gallery.simulate(model,film)
            if Gallery.screen == "local-player" {
                model.session = app
                model.choose()
            }''')
source = source.replace("AVURLAsset(url: stream.url)", 'AVURLAsset(url: Bundle.main.url(forResource: "grid", withExtension: "mp4")!)')
source = source.replace("var allowed: Bool {", "var allowed: Bool { if Gallery.screen == \"local-player\" { return false };")
watch.write_text(source)
# Coordinate dispatch on shared simulators can outlast the auto-hide timeout.
transport = work / "EnjoyMovie/Transport.swift"
transport.write_text(transport.read_text().replace("hideAt = Date().addingTimeInterval(delay)",
    'hideAt = Date().addingTimeInterval(Gallery.screen == "local-player" ? 90 : delay)'))
session = work / "EnjoyMovie/Session.swift"
session.write_text(session.read_text().replace("func persist() {", 'func persist() { if Gallery.screen == "local-player" { return }'))
