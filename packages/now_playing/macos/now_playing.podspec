# Builds the vendored mediaremote-adapter into now_playing.framework, which
# /usr/bin/perl loads to read what's playing (see lib/src/macos.dart).
Pod::Spec.new do |s|
  s.name             = 'now_playing'
  s.version          = '0.1.0'
  s.summary          = 'Now playing information through mediaremote-adapter.'
  s.homepage         = 'https://github.com/ungive/mediaremote-adapter'
  s.license          = { :type => 'BSD', :file => 'mediaremote-adapter/LICENSE' }
  s.author           = { 'Radio Host' => 'noreply@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'mediaremote-adapter/include/*.h',
                       'mediaremote-adapter/src/**/*.{h,m}'
  s.public_header_files = 'mediaremote-adapter/include/*.h'
  s.resources        = 'mediaremote-adapter/bin/mediaremote-adapter.pl'
  s.requires_arc     = true
  s.frameworks       = 'Foundation', 'AppKit'
  s.weak_frameworks  = 'UniformTypeIdentifiers'
  s.dependency 'FlutterMacOS'
  s.platform         = :osx, '10.15'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'HEADER_SEARCH_PATHS' => '"${PODS_TARGET_SRCROOT}/mediaremote-adapter/src" "${PODS_TARGET_SRCROOT}/mediaremote-adapter/include"',
    # Perl looks the adapter's functions up by name.
    'GCC_SYMBOLS_PRIVATE_EXTERN' => 'NO',
    'OTHER_CFLAGS' => '-fvisibility=default',
  }
end
