Pod::Spec.new do |s|
  s.name             = 'system_audio_capture'
  s.version          = '0.1.0'
  s.summary          = 'System audio capture through a Core Audio process tap.'
  s.homepage         = 'https://github.com/tytydraco/audio-share'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Audio Share' => 'noreply@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.frameworks       = 'CoreAudio', 'AudioToolbox', 'Foundation'
  s.dependency 'FlutterMacOS'
  s.platform         = :osx, '10.15'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
