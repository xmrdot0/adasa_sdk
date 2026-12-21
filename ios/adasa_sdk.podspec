Pod::Spec.new do |s|
  s.name             = 'adasa_sdk'
  s.version          = '0.1.0'
  s.summary          = 'Session replay for Flutter, masked on the device.'
  s.description      = <<-DESC
Encodes masked frames for the Adasa session replay SDK.
                       DESC
  s.homepage         = 'https://adasa.io'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Adasa' => 'sdk@adasa.io' }
  s.source           = { :path => '.' }
  s.source_files = 'adasa_sdk/Sources/adasa_sdk/**/*.swift'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
  s.resource_bundles = {'adasa_sdk_privacy' => ['adasa_sdk/Sources/adasa_sdk/PrivacyInfo.xcprivacy']}
end
