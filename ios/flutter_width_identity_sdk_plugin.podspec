#
# Flutter plugin for the WIDTH Identity Verification SDK (KYC / KYB).
#
# The native WidthIdentity pod resolves from WIDTH's private Specs repo — the
# host app's Podfile must declare both sources (see README):
#   source 'https://github.com/width-com/Specs.git'
#   source 'https://cdn.cocoapods.org/'
#
Pod::Spec.new do |s|
  s.name             = 'flutter_width_identity_sdk_plugin'
  s.version          = '1.0.0'
  s.summary          = 'Flutter plugin for the WIDTH Identity Verification SDK (KYC/KYB).'
  s.description      = <<-DESC
Flutter plugin wrapping the native WidthIdentity SDK: document capture,
liveness and identity verification presented as a full-screen native flow.
                       DESC
  s.homepage         = 'https://width.com'
  s.license          = { :type => 'Commercial', :file => '../LICENSE' }
  s.author           = { 'WIDTH' => 'support@width.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.platform         = :ios, '16.0'
  s.swift_version    = '5.9'

  s.dependency 'Flutter'
  s.dependency 'WidthIdentity', '~> 1.0'

  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
