import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

void main() {
  runApp(const SoloVideoApp());
}

class SoloVideoApp extends StatelessWidget {
  const SoloVideoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: SoloVideoScreen(),
    );
  }
}

class SoloVideoScreen extends StatefulWidget {
  const SoloVideoScreen({super.key});

  @override
  State<SoloVideoScreen> createState() => _SoloVideoScreenState();
}

class _SoloVideoScreenState extends State<SoloVideoScreen> {
  late final VideoPlayerController _controller;
  bool _initialized = false;
  bool _showOverlayIcon = false;
  IconData _overlayIcon = Icons.play_arrow;

  // Scrub / vitesse
  Duration _dragStartPosition = Duration.zero;
  double _dragPixels = 0;
  double _currentVelocity = 0.0; // < 0 = reverse émulé, > 0 = forward
  double _speedFactor = 1.0; // 0 → pause, 1 → normal, 2 → x2
  int _direction = 0; // -1 = reverse, 0 = pause, 1 = forward
  bool _showSpeedIndicator = false;
  Timer? _reverseTimer;

  // A/B loop (A = début du long press, B = fin du long press)
  Duration? _pointA;
  Duration? _pointB;
  bool _isABLooping = false;
  bool _isABReverse = false; // true = boucle en lecture arrière
  bool _isPalindrome = false; // true = mode ping-pong A↔B
  bool _palindromeForward = true; // sens courant en mode palindrome
  Timer? _abLoopTimer;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.asset('assets/videos/sample.mp4')
      ..setLooping(true)
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() {
          _initialized = true;
        });
      });
  }

  @override
  void dispose() {
    _stopReverseTimer();
    _stopABLoopTimer();
    _controller.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    if (!_initialized) return;

    final isPlaying = _controller.value.isPlaying;
    if (isPlaying) {
      _controller.pause();
      _stopABLoopTimer();
      _showFeedbackIcon(Icons.pause);
    } else {
      if (_isABLooping && _pointA != null && _pointB != null) {
        _startABLoopTimer();
      }
      if (_direction < 0 && _speedFactor > 0.05) {
        // Reprise en reverse
        _currentVelocity = -_speedFactor;
        _controller.pause();
        _startReverseTimer();
      } else if (_speedFactor > 0.05) {
        // Reprise en forward
        _direction = 1;
        _controller.setPlaybackSpeed(_speedFactor.clamp(0.1, 2.0));
        _controller.play();
      } else {
        _controller.pause();
      }
      _showFeedbackIcon(Icons.play_arrow);
    }
  }

  void _showFeedbackIcon(IconData icon) {
    setState(() {
      _overlayIcon = icon;
      _showOverlayIcon = true;
    });

    Future<void>.delayed(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() {
        _showOverlayIcon = false;
      });
    });
  }

  void _startReverseTimer() {
    _stopReverseTimer();
    const period = Duration(milliseconds: 33); // ~30 "fps" en reverse
    _reverseTimer = Timer.periodic(period, (timer) {
      if (!_initialized || _currentVelocity >= 0) {
        _stopReverseTimer();
        return;
      }

      final pos = _controller.value.position;
      final durationMs = _controller.value.duration.inMilliseconds;
      // Pas de temps dépendant de la vitesse mais borné pour garder de la fluidité
      final speed = _currentVelocity.abs().clamp(0.2, 2.0);
      final deltaMs =
          (period.inMilliseconds * (0.5 + speed)).round().clamp(16, 80);

      int newMs = pos.inMilliseconds - deltaMs;
      if (newMs <= 0) {
        newMs = 0;
        _stopReverseTimer();
      }

      newMs = newMs.clamp(0, durationMs);
      _controller.seekTo(Duration(milliseconds: newMs));
    });
  }

  void _stopReverseTimer() {
    _reverseTimer?.cancel();
    _reverseTimer = null;
  }

  void _startABLoopTimer() {
    _stopABLoopTimer();
    if (_pointA == null || _pointB == null) return;
    if (_pointA == _pointB) return;

    const period = Duration(milliseconds: 40);
    _abLoopTimer = Timer.periodic(period, (timer) {
      if (!_initialized || !_isABLooping) {
        _stopABLoopTimer();
        return;
      }
      final pos = _controller.value.position;
      final a = _pointA!;
      final b = _pointB!;
      final low = a < b ? a : b;
      final high = a < b ? b : a;

      if (_isPalindrome) {
        // Mode ping-pong: on change de sens aux bornes
        if (_palindromeForward) {
          // On va de low vers high
          if (pos >= high) {
            _palindromeForward = false;
            _isABReverse = true;
            _direction = -1;
            _currentVelocity = -_speedFactor;
            _controller.pause();
            _startReverseTimer();
          }
        } else {
          // On va de high vers low (reverse)
          if (pos <= low) {
            _palindromeForward = true;
            _isABReverse = false;
            _stopReverseTimer();
            _direction = 1;
            _controller.setPlaybackSpeed(_speedFactor.clamp(0.1, 2.0));
            _controller.play();
          }
        }
      } else {
        // Mode boucle simple
        if (_isABReverse) {
          // Boucle en reverse : de high -> low
          if (pos <= low) {
            _controller.seekTo(high);
          }
        } else {
          // Boucle en forward : de low -> high
          if (pos >= high) {
            _controller.seekTo(low);
          }
        }
      }
    });
  }

  void _stopABLoopTimer() {
    _abLoopTimer?.cancel();
    _abLoopTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _initialized
          ? GestureDetector(
              onTap: _togglePlayPause,
              onLongPressStart: (details) {
                if (!_initialized) return;
                // Début de l'appui long → point A
                final currentPos = _controller.value.position;
                setState(() {
                  _pointA = currentPos;
                  _pointB = null;
                  _isABLooping = false;
                  // On capture le sens courant (vitesse) au moment où on démarre A/B
                  _isABReverse = _currentVelocity < 0;
                  _isPalindrome = false;
                  _palindromeForward = !_isABReverse;
                });
                _stopABLoopTimer();
              },
              onLongPressEnd: (details) {
                if (!_initialized) return;
                // Fin de l'appui long → point B et activation éventuelle de la boucle
                final currentPos = _controller.value.position;
                setState(() {
                  _pointB = currentPos;
                  if (_pointA != null && _pointB != null && _pointA != _pointB) {
                    _isABLooping = true;
                  } else {
                    _isABLooping = false;
                  }
                });
                if (_isABLooping) {
                  if (_isABReverse) {
                    // Boucle en reverse : on s'assure d'être en mode reverse émulé
                    _direction = -1;
                    _currentVelocity = -_speedFactor;
                    _controller.pause();
                    _startReverseTimer();
                  } else {
                    // Boucle en forward classique
                    _stopReverseTimer();
                    _direction = 1;
                    _controller.setPlaybackSpeed(_speedFactor.clamp(0.1, 2.0));
                    _controller.play();
                  }
                  _startABLoopTimer();
                } else {
                  _stopABLoopTimer();
                }
              },
              onHorizontalDragStart: (details) {
                if (!_initialized) return;
                _stopReverseTimer();
                _stopABLoopTimer();
                _controller.pause();
                _dragStartPosition = _controller.value.position;
                _dragPixels = 0;
                _direction = 0;
              },
              onHorizontalDragUpdate: (details) {
                if (!_initialized) return;

                _dragPixels += details.delta.dx;

                // Le drag horizontal sert surtout à scruber + définir le sens
                if (details.delta.dx > 0) {
                  _direction = 1;
                } else if (details.delta.dx < 0) {
                  _direction = -1;
                }
                var v = _direction * _speedFactor;
                setState(() {
                  _currentVelocity = v;
                  _showSpeedIndicator = v.abs() > 0.05;
                });

                // Position de scrub
                const pixelsPerSecond = 80.0; // 80 px = 1 s (plus sensible)
                final secondsOffset = _dragPixels / pixelsPerSecond;
                final baseSeconds =
                    _dragStartPosition.inMilliseconds / 1000.0 + secondsOffset;
                final durationSeconds =
                    _controller.value.duration.inMilliseconds / 1000.0;
                final clampedSeconds =
                    baseSeconds.clamp(0.0, durationSeconds.toDouble());

                _controller.seekTo(
                  Duration(milliseconds: (clampedSeconds * 1000).round()),
                );
              },
              onHorizontalDragEnd: (details) {
                if (!_initialized) return;

                if (_direction == 0 || _speedFactor <= 0.05) {
                  // Vitesse quasi nulle → on reste en pause
                  _stopReverseTimer();
                  _controller.pause();
                  setState(() {
                    _currentVelocity = 0.0;
                  });
                } else if (_direction > 0) {
                  // Lecture forward à vitesse > 0
                  _stopReverseTimer();
                  _controller.setPlaybackSpeed(_speedFactor.clamp(0.1, 2.0));
                  _controller.play();
                } else {
                  // Reverse émulé via seeks périodiques
                  _stopABLoopTimer();
                  _controller.pause();
                  _currentVelocity = -_speedFactor;
                  _startReverseTimer();
                }

                // Masquer progressivement l'indicateur de vitesse
                Future<void>.delayed(const Duration(milliseconds: 800), () {
                  if (!mounted) return;
                  setState(() {
                    _showSpeedIndicator = false;
                  });
                });
              },
              behavior: HitTestBehavior.opaque,
              child: Center(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AspectRatio(
                      aspectRatio: _controller.value.aspectRatio,
                      child: VideoPlayer(_controller),
                    ),
                    if (_showOverlayIcon)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 24),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black45,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              child: Icon(
                                _overlayIcon,
                                color: Colors.white70,
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_showSpeedIndicator)
                      Positioned(
                        bottom: 24,
                        left: 24,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            child: Text(
                              '${_direction >= 0 ? '' : '-'}${_speedFactor.toStringAsFixed(1)}x',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Curseur vertical de vitesse sur le côté droit
                    Positioned(
                      right: 8,
                      top: 80,
                      bottom: 80,
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: SizedBox(
                          width: 140,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: SliderComponentShape.noOverlay,
                            ),
                            child: Slider(
                              value: _speedFactor.clamp(0.0, 2.0),
                              min: 0,
                              max: 2,
                              divisions: 20,
                              label: '${_speedFactor.toStringAsFixed(1)}x',
                              onChanged: (value) {
                                setState(() {
                                  _speedFactor = value;
                                  _currentVelocity = _direction * _speedFactor;
                                  _showSpeedIndicator =
                                      _speedFactor > 0.05 && _direction != 0;
                                });

                                if (_direction > 0) {
                                  if (_speedFactor <= 0.05) {
                                    _stopReverseTimer();
                                    _controller.pause();
                                  } else {
                                    _stopReverseTimer();
                                    _controller.setPlaybackSpeed(
                                      _speedFactor.clamp(0.1, 2.0),
                                    );
                                    _controller.play();
                                  }
                                } else if (_direction < 0) {
                                  if (_speedFactor <= 0.05) {
                                    _stopReverseTimer();
                                    _controller.pause();
                                  } else {
                                    _controller.pause();
                                    _currentVelocity = -_speedFactor;
                                    _startReverseTimer();
                                  }
                                }
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_pointA != null)
                      Positioned(
                        top: 24,
                        left: 24,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Text(
                              'A ${(_pointA!.inMilliseconds / 1000.0).toStringAsFixed(1)}s',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_pointB != null)
                      Positioned(
                        top: 24,
                        right: 24,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Text(
                              'B ${(_pointB!.inMilliseconds / 1000.0).toStringAsFixed(1)}s',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_isABLooping)
                      Positioned(
                        top: 24,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Bouton pour sortir de la boucle
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  _isABLooping = false;
                                  _isPalindrome = false;
                                });
                                _stopABLoopTimer();
                              },
                              child: DecoratedBox(
                                decoration: const BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius:
                                      BorderRadius.all(Radius.circular(14)),
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    '✕ A↔B',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Bouton pour basculer loop ↔ palindrome
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  _isPalindrome = !_isPalindrome;
                                  // Réinitialiser le sens au moment du toggle
                                  _palindromeForward = !_isABReverse;
                                });
                              },
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: _isPalindrome
                                      ? Colors.white10
                                      : Colors.black87,
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(14),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    _isPalindrome ? '⇄ palindrome' : '↻ loop',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            )
          : const Center(
              child: CircularProgressIndicator(
                color: Colors.white,
              ),
            ),
    );
  }
}
