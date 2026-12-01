// The audio handler now lives in globals.dart (that is where MyAudioHandler
// has always been used from). This file only re-exports it so nothing breaks
// if another file still imports audio_handler.dart.
export 'globals.dart' show MyAudioHandler, initAudioService;