#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint flutter_local_ai.podspec' to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'flutter_local_ai'
  # Must track pubspec.yaml's version. CocoaPods resolves the iOS and macOS
  # halves of this plugin against the podspec, not the pubspec, so a stale
  # number leaves a pod nobody can trace back to the release it shipped in.
  # The "Check the podspec version matches the pubspec version" guard in
  # .github/workflows/publish.yml enforces this at the tag, by parsing the
  # line below: keep it one single-quoted literal on its own line.
  s.version          = '0.5.0'
  s.summary          = 'Flutter plugin for handling Flutter Local AI'
  s.description      = <<-DESC
Flutter plugin for handling Flutter Local AI.
                       DESC
  s.homepage         = 'https://github.com/kekko7072/flutter_local_ai'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Francesco Vezzani' => 'pub.dev@vezz.io' }
  s.source           = { :path => '.' }
  s.source_files = 'flutter_local_ai/Classes/**/*'

  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  s.ios.deployment_target = '13.0'
  s.osx.deployment_target = '12.0'

  # Flutter.framework has no i386 slice. Exclude only that: restricting the
  # simulator to x86_64 (VALID_ARCHS) left the pod without an arm64 slice, so
  # CocoaPods builds for an Apple silicon simulator could not find the module.
  # Keep this in step with Package.swift: same sources (flutter_local_ai/Classes)
  # and the same iOS 13 / macOS 12 floors.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
