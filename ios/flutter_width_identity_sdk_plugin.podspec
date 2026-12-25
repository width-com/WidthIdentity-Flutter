#
# The native WidthIdentity pod resolves from WIDTH's Specs repo — the host
# app's Podfile must declare both sources (see README):
#   source 'https://github.com/width-com/Specs.git'
#   source 'https://cdn.cocoapods.org/'
#
Pod::Spec.new do |s|
  s.name             = 'flutter_width_identity_sdk_plugin'
  s.version          = '1.0.5-platform'
  s.summary          = 'WIDTH Identity Verification Flutter Plugin (KYC/KYB)'
  s.homepage         = 'https://www.width.com/'
  s.license          = { :type => 'Proprietary', :text => '© 2014 - 2026 WIDTH Pte. Ltd.' }
  s.author           = { 'WIDTH Pte. Ltd.' => 'long@width.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.swift_version    = '5.9'
  s.ios.deployment_target = '16.0'

  s.dependency 'Flutter'
  s.dependency 'WidthIdentity', '1.0.18-platform'

  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
