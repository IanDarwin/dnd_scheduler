Pod::Spec.new do |s|
  s.name             = 'dnd_scheduler'
  s.version          = '0.2.0'
  s.summary          = 'Schedule Do Not Disturb windows (reminder fallback on iOS).'
  s.homepage         = 'https://example.com/dnd_scheduler'
  s.license          = { :type => 'MIT' }
  s.author           = { 'dnd_scheduler' => 'dev@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '12.0'
  s.swift_version    = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
