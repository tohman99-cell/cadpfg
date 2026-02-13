import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import 'dart:io';
import 'dart:math' as math;
import '../models/drawing_elements.dart';
import '../utils/app_state.dart';
import '../utils/snapping_engine.dart';
import 'package:uuid/uuid.dart';

// Helper to calculate symbol bounds
Rect getSymbolBounds(SymbolElement symbol) {
  if (symbol.elements.isEmpty) {
    return Rect.fromCenter(center: symbol.position, width: 50, height: 50);
  }
  
  double minX = double.infinity, maxX = double.negativeInfinity;
  double minY = double.infinity, maxY = double.negativeInfinity;
  
  void processElement(DrawingElement el) {
     if (el is StrokeElement) {
        for (var p in el.points) {
           if (p.dx < minX) {
             minX = p.dx;
           }
           if (p.dx > maxX) {
             maxX = p.dx;
           }
           if (p.dy < minY) {
             minY = p.dy;
           }
           if (p.dy > maxY) {
             maxY = p.dy;
           }
        }
     } else if (el is TextElement) {
        // Approx
        minX = math.min(minX, el.position.dx);
        maxX = math.max(maxX, el.position.dx + el.text.length * el.fontSize * 0.6);
        minY = math.min(minY, el.position.dy);
        maxY = math.max(maxY, el.position.dy + el.fontSize);
     } else if (el is ImageElement) {
        minX = math.min(minX, el.position.dx);
        maxX = math.max(maxX, el.position.dx + el.width);
        minY = math.min(minY, el.position.dy);
        maxY = math.max(maxY, el.position.dy + el.height);
     } else if (el is RectangleElement) {
        minX = math.min(minX, el.position.dx);
        maxX = math.max(maxX, el.position.dx + el.width);
        minY = math.min(minY, el.position.dy);
        maxY = math.max(maxY, el.position.dy + el.height);
     }
  }
  
  for (var el in symbol.elements) {
     processElement(el);
  }
  
  if (minX == double.infinity) {
    return Rect.fromCenter(center: symbol.position, width: 50, height: 50);
  }
  
  // Bounds are local to symbol (usually centered at 0,0 if normalized)
  // Apply scale
  double w = (maxX - minX) * symbol.scale;
  double h = (maxY - minY) * symbol.scale;
  
  return Rect.fromLTWH(
     symbol.position.dx + minX * symbol.scale,
     symbol.position.dy + minY * symbol.scale,
     w, h
  );
}

class DrawingCanvas extends StatefulWidget {
  final AppState appState;
  final Size size;
  final Size? logicalSize; // The effective size of the canvas in document units
  final Function(Rect)? onSelectionComplete;
  final Function(Offset)? onColorPick;

  const DrawingCanvas({super.key, required this.appState, required this.size, this.logicalSize, this.onSelectionComplete, this.onColorPick});

  @override
  State<DrawingCanvas> createState() => _DrawingCanvasState();
}

class _DrawingCanvasState extends State<DrawingCanvas> {
  DrawingElement? activeElement;
  Offset? currentCursor;
  
  // For interaction (Move/Rotate)
  DrawingElement? selectedElement;
  Offset? _lastPanPos;
  
  // For selection tool (Extract)
  Offset? _selectionStart;
  Offset? _selectionEnd;

  // Smart Alignment Guides
  List<LineElement> _activeGuides = [];

  // Inline Text Editing
  bool _isEditingText = false;
  TextElement? _editingTextElement;
  final TextEditingController _textController = TextEditingController();
  final FocusNode _textFocusNode = FocusNode();

  // Image cache
  final Map<String, ui.Image> _imageCache = {};

  // Gesture tracking
  int _pointerCount = 0;

  @override
  void initState() {
    super.initState();
    _loadImages();
    widget.appState.addListener(_loadImages);
  }
  
  @override
  void dispose() {
    widget.appState.removeListener(_loadImages);
    _textController.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  void _loadImages() {
     if (mounted) {
       setState(() {});
     }
     final elements = widget.appState.getCurrentPageElements();
     _loadImagesRecursive(elements);
  }
  
  void _loadImagesRecursive(List<DrawingElement> elements) {
    for (var el in elements) {
      if (el is ImageElement) {
         if (!_imageCache.containsKey(el.imagePath)) {
            _loadImage(el.imagePath);
         }
      } else if (el is SymbolElement) {
         _loadImagesRecursive(el.elements);
      }
    }
  }

  Future<void> _loadImage(String path) async {
    try {
       final data = await File(path).readAsBytes();
       final buffer = await ui.ImmutableBuffer.fromUint8List(data);
       final codec = await ui.instantiateImageCodecFromBuffer(buffer);
       final frame = await codec.getNextFrame();
       if (mounted) {
         setState(() {
           _imageCache[path] = frame.image;
         });
       }
    } catch (e) {
      debugPrint("Failed to load image $path: $e");
    }
  }

  double get _scale {
    if (widget.logicalSize == null) {
      return 1.0;
    }
    // Fit logical size into widget size (contain)
    double sx = widget.size.width / widget.logicalSize!.width;
    double sy = widget.size.height / widget.logicalSize!.height;
    return math.min(sx, sy);
  }

  Offset get _offset {
    if (widget.logicalSize == null) {
      return Offset.zero;
    }
    double scale = _scale;
    double dx = (widget.size.width - widget.logicalSize!.width * scale) / 2;
    double dy = (widget.size.height - widget.logicalSize!.height * scale) / 2;
    return Offset(dx, dy);
  }

  Offset _toLogical(Offset screen) {
    return (screen - _offset) / _scale;
  }
  
  // Dynamic threshold for hit testing and snapping based on zoom level.
  // 10.0 screen pixels converted to logical units.
  double get _hitThreshold => 10.0 / _scale;
  
  // Dynamic snapping distance based on sensitivity setting.
  double get _snapDistance => widget.appState.snappingSensitivity / _scale;

  @override
  Widget build(BuildContext context) {
    // If tool is hand, we want to allow InteractiveViewer to handle gestures.
    final isHand = widget.appState.currentTool == DrawingElementType.hand;

    return Stack(
      children: [
                        Listener(
                          onPointerDown: (event) {
                            _pointerCount++;
                            if (_pointerCount == 2) {
                              widget.appState.enableAutoPan();
                            }
                            if (_pointerCount > 1) {
                              // Abort any active drawing if a second finger is placed
                              setState(() {
                                activeElement = null;
                                _selectionStart = null;
                                _selectionEnd = null;
                                _activeGuides = [];
                              });
                            } else {
                              setState(() {});
                            }
                          },
                          onPointerUp: (event) {
                            setState(() {
                              _pointerCount--;
                              if (_pointerCount <= 0) {
                                _pointerCount = 0;
                                widget.appState.disableAutoPan();
                              }
                            });
                          },
                          onPointerCancel: (event) {
                            setState(() {
                              _pointerCount = 0;
                              widget.appState.disableAutoPan();
                            });
                          },
                          child: IgnorePointer(
                            ignoring: _pointerCount > 1,                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanStart: isHand ? null : (details) {
                        if (_pointerCount == 1) {
                          _onPanStart(details.localPosition);
                        }
                      },
                      onPanUpdate: isHand ? null : (details) {
                        if (_pointerCount == 1) {
                          _onPanUpdate(details.localPosition);
                        }
                      },
                      onPanEnd: isHand ? null : (details) {
                        _onPanEnd();
                      },
                      onTapUp: isHand ? null : (details) {
                        if (_pointerCount <= 1) {
                          _onTap(details.localPosition);
                        }
                      },
                      child: CustomPaint(
                        size: widget.size,
                        painter: ElementsPainter(
                          elements: widget.appState.getCurrentPageElements(),
                          activeElement: activeElement,
                          selectedElement: selectedElement,
                          snapPoint: currentCursor,
                          scale: _scale,
                          offset: _offset,
                          logicalSize: widget.logicalSize,
                          selectionRect: (_selectionStart != null && _selectionEnd != null) ? Rect.fromPoints(_selectionStart!, _selectionEnd!) : null,
                          imageCache: _imageCache,
                          activeGuides: _activeGuides,
                          currentStrokeWidth: widget.appState.currentStrokeWidth,
                        ),
                      ),
                    ),
                  ),
                ),
        // Hidden TextField to capture keyboard input
        if (_isEditingText)
          Opacity(
            opacity: 0,
            child: SizedBox(
              width: 1,
              height: 1,
              child: TextField(
                controller: _textController,
                focusNode: _textFocusNode,
                autofocus: true,
                onChanged: (val) {
                  setState(() {
                    if (_editingTextElement != null) {
                      _editingTextElement!.text = val;
                    }
                  });
                },
                onSubmitted: (_) => _finishTextEditing(),
                onEditingComplete: () => _finishTextEditing(),
              ),
            ),
          ),
      ],
    );
  }

  void _finishTextEditing() {
    if (!_isEditingText) {
      return;
    }

    if (_textController.text.isNotEmpty) {
      if (_editingTextElement != null && !widget.appState.getCurrentPageElements().contains(_editingTextElement)) {
        widget.appState.addElement(_editingTextElement!);
      }
      widget.appState.finishCurrentAction();
      widget.appState.refresh();
    }
    
    setState(() {
      _isEditingText = false;
      _editingTextElement = null;
      activeElement = null;
      _textController.clear();
      _textFocusNode.unfocus();
    });
  }

  void _onPanStart(Offset screenPos) {
    Offset start = _toLogical(screenPos);
    final state = widget.appState;
    final uuid = const Uuid().v4();
    _lastPanPos = start;
    _activeGuides = []; // Reset guides

    if (state.currentTool == DrawingElementType.extract) {
       _selectionStart = start;
       _selectionEnd = start;
    } else if (state.currentTool == DrawingElementType.move) {
      _selectElementAt(start);
    } else if (state.currentTool == DrawingElementType.rotate) {
      _selectElementAt(start);
    } else if (state.currentTool == DrawingElementType.stroke || state.currentTool == DrawingElementType.rubber) {
      activeElement = StrokeElement(
        id: uuid,
        color: state.currentTool == DrawingElementType.rubber ? Colors.transparent : state.currentColor,
        strokeWidth: state.currentStrokeWidth,
        points: [start],
        isEraser: state.currentTool == DrawingElementType.rubber,
      );
    } else if (state.currentTool == DrawingElementType.line) {
      Offset snappedStart = start;
      if (state.isSnappingEnabled || state.isSymbolSnappingEnabled) {
         final result = SnappingEngine.snapToGuides(start, state.getCurrentPageElements(), snapDistance: _snapDistance);
         snappedStart = result.snappedPoint;
         _activeGuides = result.guides;
      }

      activeElement = LineElement(
        id: uuid,
        color: state.currentColor,
        strokeWidth: state.currentStrokeWidth,
        start: snappedStart,
        end: snappedStart, 
      );
    } else if (state.currentTool == DrawingElementType.rectangle) {
      activeElement = RectangleElement(
        id: uuid,
        color: state.currentColor,
        strokeWidth: state.currentStrokeWidth,
        position: start,
        width: 0,
        height: 0,
      );
    } else if (state.currentTool == DrawingElementType.circle) {
      activeElement = CircleElement(
        id: uuid,
        color: state.currentColor,
        strokeWidth: state.currentStrokeWidth,
        center: start,
        radius: 0,
      );
    }
    setState(() {});
  }

  void _onPanUpdate(Offset screenPos) {
    Offset current = _toLogical(screenPos);
    currentCursor = current;
    final state = widget.appState;
    _activeGuides = []; // clear previous guides for update

    if (state.currentTool == DrawingElementType.extract) {
       _selectionEnd = current;
       setState(() {});
       return;
    } else if (state.currentTool == DrawingElementType.move && selectedElement != null && _lastPanPos != null) {
       Offset delta = current - _lastPanPos!;
       _moveElement(selectedElement!, delta);
       _lastPanPos = current;
       setState(() {});
       return;
    } else if (state.currentTool == DrawingElementType.rotate && selectedElement != null) {
       Offset center = _getElementCenter(selectedElement!);
       double angle = math.atan2(current.dy - center.dy, current.dx - center.dx);
       
       const snapStep = 45 * math.pi / 180;
       const snapThreshold = 10 * math.pi / 180;
       
       double snappedAngle = (angle / snapStep).round() * snapStep;
       if ((angle - snappedAngle).abs() < snapThreshold) {
         angle = snappedAngle;
       }
       
       selectedElement!.rotation = angle;
       setState(() {});
       return;
    }

    if (activeElement == null) {
      return;
    }

    if (activeElement is StrokeElement) {
      (activeElement as StrokeElement).points.add(current);
    } else if (activeElement is LineElement) {
      Offset end = current;
      
      if ((state.isSnappingEnabled && state.isSmartGuidesEnabled) || (state.isSymbolSnappingEnabled && state.isSmartGuidesEnabled)) {
        final result = SnappingEngine.snapToGuides(current, state.getCurrentPageElements(), snapDistance: _snapDistance);
        end = result.snappedPoint;
        _activeGuides = result.guides;
      } else if (state.isSnappingEnabled || state.isSymbolSnappingEnabled) {
        Offset? snap = SnappingEngine.snapToPoint(current, state.getCurrentPageElements(), snapDistance: _snapDistance);
        if (snap != null) {
          end = snap;
        }
      }
      
      if (state.isOrthogonalLinesEnabled) {
         Offset start = (activeElement as LineElement).start;
         if ((end.dx - start.dx).abs() > (end.dy - start.dy).abs()) {
            end = Offset(end.dx, start.dy); // Horizontal
         } else {
            end = Offset(start.dx, end.dy); // Vertical
         }
      }
      
      if (!state.isSmartGuidesEnabled && !state.isOrthogonalLinesEnabled && _activeGuides.isEmpty && state.isSnappingEnabled) {
          Offset start = (activeElement as LineElement).start;
          if ((current.dx - start.dx).abs() < _hitThreshold || (current.dy - start.dy).abs() < _hitThreshold) {
             end = SnappingEngine.snapToAxis(start, current);
          }
      }

      (activeElement as LineElement).end = end;
    } else if (activeElement is RectangleElement) {
       final rect = activeElement as RectangleElement;
       rect.width = current.dx - rect.position.dx;
       rect.height = current.dy - rect.position.dy;
    } else if (activeElement is CircleElement) {
       final circle = activeElement as CircleElement;
       circle.radius = (current - circle.center).distance;
    }
    setState(() {});
  }

  void _onPanEnd() {
    _activeGuides = []; // Clear guides on end

    if (widget.appState.currentTool == DrawingElementType.extract) {
       if (_selectionStart != null && _selectionEnd != null && widget.onSelectionComplete != null) {
          widget.onSelectionComplete!(Rect.fromPoints(_selectionStart!, _selectionEnd!));
       }
       _selectionStart = null;
       _selectionEnd = null;
       setState(() {});
       return;
    }

    if (activeElement != null) {
      widget.appState.addElement(activeElement!);
      activeElement = null;
      currentCursor = null;
      setState(() {});
    }
    if (widget.appState.currentTool == DrawingElementType.move || widget.appState.currentTool == DrawingElementType.rotate) {
      widget.appState.finishCurrentAction();
    }
  }

  void _onTap(Offset screenPos) {
    Offset position = _toLogical(screenPos);
    final state = widget.appState;
    _activeGuides = [];

    if (state.currentTool == DrawingElementType.eyedropper) {
       widget.onColorPick?.call(position);
       return;
    }

    if (_isEditingText) {
      _finishTextEditing();
      return;
    }

    if (state.currentTool == DrawingElementType.text) {
      String initialText = state.isAutoIncrementEnabled ? state.lastTextValue : "";
      setState(() {
        _isEditingText = true;
        _textController.text = initialText;
        _textController.selection = TextSelection.fromPosition(TextPosition(offset: _textController.text.length));
        final uuid = const Uuid().v4();
        _editingTextElement = TextElement(
          id: uuid,
          color: widget.appState.currentColor,
          text: initialText,
          position: position,
          fontSize: widget.appState.currentTextSize,
          isBold: widget.appState.isTextBold,
        );
        activeElement = _editingTextElement;
      });
      _textFocusNode.requestFocus();
    } else if (state.currentTool == DrawingElementType.symbol && state.selectedSymbol != null) {
       final uuid = const Uuid().v4();
       Offset placementPos = position;
       
       if (state.isSymbolSnappingEnabled) {
          final result = SnappingEngine.snapToGuides(position, state.getCurrentPageElements(), snapDistance: _snapDistance);
          placementPos = result.snappedPoint;
       }

       widget.appState.addElement(SymbolElement(
         id: uuid,
         symbolId: state.selectedSymbol!.id,
         position: placementPos,
         scale: 1.0, 
         rotation: state.currentSymbolRotation,
         elements: state.selectedSymbol!.elements, 
       ));
    } else if (state.currentTool == DrawingElementType.eraser) {
       final elements = state.getCurrentPageElements();
       for (int i = elements.length - 1; i >= 0; i--) {
         if (_hitTest(elements[i], position)) {
           state.document!.annotations.firstWhere((e) => e.pageIndex == state.currentPageIndex).elements.removeAt(i);
           state.finishCurrentAction(); 
           state.refresh(); 
           return;
         }
       }
    } else if (state.currentTool == DrawingElementType.move || state.currentTool == DrawingElementType.rotate) {
       _selectElementAt(position);
       setState((){});
       
       if (selectedElement != null && selectedElement is TextElement) {
          setState(() {
            _isEditingText = true;
            _editingTextElement = selectedElement as TextElement;
            _textController.text = _editingTextElement!.text;
            activeElement = null; // It's already in the elements list
          });
          _textFocusNode.requestFocus();
       }
    }
  }
  
  void _selectElementAt(Offset position) {
      final elements = widget.appState.getCurrentPageElements();
      selectedElement = null;
      DrawingElement? topMostNonSymbol;

      for (int i = elements.length - 1; i >= 0; i--) {
         if (_hitTest(elements[i], position)) {
           if (elements[i] is SymbolElement) {
             selectedElement = elements[i];
             return;
           }
           topMostNonSymbol ??= elements[i];
         }
      }
      selectedElement = topMostNonSymbol;
  }

  void _moveElement(DrawingElement el, Offset delta) {
    if (el is StrokeElement) {
       el.points = el.points.map((p) => p + delta).toList();
    } else if (el is LineElement) {
       el.start += delta;
       el.end += delta;
    } else if (el is TextElement) {
       el.position += delta;
    } else if (el is SymbolElement) {
       el.position += delta;
    } else if (el is RectangleElement) {
       el.position += delta;
    } else if (el is CircleElement) {
       el.center += delta;
    }
  }
  
  Offset _getElementCenter(DrawingElement el) {
    if (el is LineElement) {
      return (el.start + el.end) / 2;
    }
    if (el is TextElement) {
      return el.position; // Approx
    }
    if (el is SymbolElement) {
      return el.position;
    }
    if (el is RectangleElement) {
      return el.position + Offset(el.width/2, el.height/2);
    }
    if (el is CircleElement) {
      return el.center;
    }
    if (el is StrokeElement) {
       if (el.points.isEmpty) {
         return Offset.zero;
       }
       double sx = 0, sy = 0;
       for(var p in el.points) { sx+=p.dx; sy+=p.dy; }
       return Offset(sx/el.points.length, sy/el.points.length);
    }
    return Offset.zero;
  }

  bool _hitTest(DrawingElement el, Offset pos) {
    double threshold = _hitThreshold;
    
    if (el is LineElement) {
      return _distToSegment(pos, el.start, el.end) < threshold;
    } else if (el is StrokeElement) {
       for (var p in el.points) {
         if ((p - pos).distance < threshold) {
           return true;
         }
       }
       return false;
    } else if (el is TextElement) {
       final dx = (pos.dx - el.position.dx).abs();
       final dy = (pos.dy - el.position.dy).abs();
       return dx < (el.text.length * el.fontSize * 0.6) && dy < el.fontSize; 
    } else if (el is SymbolElement) {
       return getSymbolBounds(el).contains(pos);
    } else if (el is RectangleElement) {
       final rect = Rect.fromLTWH(el.position.dx, el.position.dy, el.width, el.height);
       return rect.contains(pos);
    } else if (el is CircleElement) {
       return (pos - el.center).distance <= el.radius + threshold/2;
    } else if (el is ImageElement) {
       final rect = Rect.fromLTWH(el.position.dx, el.position.dy, el.width, el.height);
       return rect.contains(pos);
    }
    return false;
  }

  double _distToSegment(Offset p, Offset v, Offset w) {
    final l2 = (v - w).distanceSquared;
    if (l2 == 0) {
      return (p - v).distance;
    }
    double t = ((p - v).dx * (w - v).dx + (p - v).dy * (w - v).dy) / l2;
    t = t.clamp(0.0, 1.0);
    final projection = Offset(v.dx + t * (w - v).dx, v.dy + t * (w - v).dy);
    return (p - projection).distance;
  }
}

class ElementsPainter extends CustomPainter {
  final List<DrawingElement> elements;
  final DrawingElement? activeElement;
  final DrawingElement? selectedElement;
  final Offset? snapPoint;
  final double scale;
  final Offset offset;
  final Size? logicalSize;
  final Rect? selectionRect;
  final Map<String, ui.Image>? imageCache;
  final List<LineElement>? activeGuides;
  final double currentStrokeWidth;

  ElementsPainter({
    required this.elements, 
    this.activeElement, 
    this.selectedElement, 
    this.snapPoint,
    this.scale = 1.0,
    this.offset = Offset.zero,
    this.logicalSize,
    this.selectionRect,
    this.imageCache,
    this.activeGuides,
    required this.currentStrokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);

    // Draw logical bounds border if applicable
    if (logicalSize != null) {
      Paint borderPaint = Paint()
        ..color = Colors.grey.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0 / scale; // Keep hairline width
      canvas.drawRect(Rect.fromLTWH(0, 0, logicalSize!.width, logicalSize!.height), borderPaint);
    }

    // Save layer to allow eraser to punch through ONLY the vectors, not the background PDF
    canvas.saveLayer(const Rect.fromLTRB(-10000, -10000, 10000, 10000), Paint());

    for (var el in elements) {
      _drawElement(canvas, el, el == selectedElement);
    }
    if (activeElement != null) {
      _drawElement(canvas, activeElement!, true);
    }
    
    canvas.restore(); // Restore saveLayer
    
    // Draw Alignment Guides
    if (activeGuides != null) {
       Paint guidePaint = Paint()
         ..color = Colors.green
         ..style = PaintingStyle.stroke
         ..strokeWidth = currentStrokeWidth / 2;
       
       for (var guide in activeGuides!) {
          double dashWidth = 5.0 / scale;
          double dashSpace = 3.0 / scale;
          double distance = (guide.end - guide.start).distance;
          if (distance > 0) {
             double currentD = 0;
             Offset dir = (guide.end - guide.start) / distance;
             while (currentD < distance) {
                canvas.drawLine(
                   guide.start + dir * currentD,
                   guide.start + dir * math.min(currentD + dashWidth, distance),
                   guidePaint
                );
                currentD += dashWidth + dashSpace;
             }
          }
       }
    }
    
    // Draw selection rect for extract tool
    if (selectionRect != null) {
      Paint selPaint = Paint()
        ..color = Colors.blue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0 / scale;
        
      Path path = Path()..addRect(selectionRect!);
      canvas.drawPath(path, selPaint);
      
      Paint fillPaint = Paint()
        ..color = Colors.blue.withValues(alpha: 0.1)
        ..style = PaintingStyle.fill;
      canvas.drawRect(selectionRect!, fillPaint);
    }
    
    canvas.restore(); // Restore transform
  }

  void _drawElement(Canvas canvas, DrawingElement el, bool isSelected) {
    bool isEraser = (el is StrokeElement && el.isEraser);
    
    Paint paint = Paint()
      ..color = isSelected ? Colors.orange : el.color
      ..strokeWidth = el.strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
      
    if (isEraser) {
       paint.blendMode = BlendMode.clear;
       paint.color = Colors.transparent; 
    }
      
    canvas.save();
    
    Offset center = Offset.zero;
    if (el is LineElement) {
      center = (el.start + el.end) / 2;
    } else if (el is TextElement) {
      center = el.position;
    } else if (el is SymbolElement) {
      center = el.position;
    } else if (el is RectangleElement) {
      center = el.position + Offset(el.width/2, el.height/2);
    } else if (el is CircleElement) {
      center = el.center;
    } else if (el is ImageElement) {
      center = el.position + Offset(el.width/2, el.height/2);
    }
    
    if (el.rotation != 0) {
      canvas.translate(center.dx, center.dy);
      canvas.rotate(el.rotation);
      canvas.translate(-center.dx, -center.dy);
    }

    if (el is StrokeElement) {
      if (el.points.isEmpty) { canvas.restore(); return; }
      Path path = Path();
      path.moveTo(el.points.first.dx, el.points.first.dy);
      for (var p in el.points) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    } else if (el is LineElement) {
      canvas.drawLine(el.start, el.end, paint);
    } else if (el is TextElement) {
      TextSpan span = TextSpan(
        text: el.text, 
        style: TextStyle(
          color: isSelected ? Colors.orange : el.color, 
          fontSize: el.fontSize,
          fontWeight: el.isBold ? FontWeight.bold : FontWeight.normal,
        )
      );
      TextPainter tp = TextPainter(text: span, textDirection: TextDirection.ltr);
      tp.layout();
      tp.paint(canvas, el.position);
      
      if (isSelected) {
         canvas.drawRect(Rect.fromLTWH(el.position.dx, el.position.dy, tp.width, tp.height), Paint()..style=PaintingStyle.stroke..color=Colors.blueAccent);
      }
    } else if (el is SymbolElement) {
      canvas.save();
      canvas.translate(el.position.dx, el.position.dy);
      canvas.scale(el.scale);
      
      canvas.saveLayer(Rect.fromCenter(center: Offset.zero, width: 2000, height: 2000), Paint());
      
      for (var subEl in el.elements) {
        _drawElement(canvas, subEl, isSelected);
      }
      
      canvas.restore(); 
      canvas.restore(); 
      
      if (isSelected) {
         canvas.drawRect(getSymbolBounds(el), Paint()..style=PaintingStyle.stroke..color=Colors.blueAccent);
      }
    } else if (el is RectangleElement) {
      canvas.drawRect(Rect.fromLTWH(el.position.dx, el.position.dy, el.width, el.height), paint);
    } else if (el is CircleElement) {
      canvas.drawCircle(el.center, el.radius, paint);
    } else if (el is ImageElement) {
       Rect rect = Rect.fromLTWH(el.position.dx, el.position.dy, el.width, el.height);
       
       if (imageCache != null && imageCache!.containsKey(el.imagePath)) {
          ui.Image img = imageCache![el.imagePath]!;
          paint.style = PaintingStyle.fill;
          paintImage(
             canvas: canvas,
             rect: rect,
             image: img,
             fit: BoxFit.fill
          );
       } else {
          paint.style = PaintingStyle.fill;
          paint.color = Colors.grey.withValues(alpha: 0.3);
          canvas.drawRect(rect, paint);
          canvas.drawRect(rect, Paint()..style=PaintingStyle.stroke..color=Colors.black);
          TextPainter tp = TextPainter(text: const TextSpan(text: "Image", style: TextStyle(color: Colors.black, fontSize: 10)), textDirection: TextDirection.ltr);
          tp.layout();
          tp.paint(canvas, rect.center - Offset(tp.width/2, tp.height/2));
       }
       
       if (isSelected) {
         canvas.drawRect(rect, Paint()..style=PaintingStyle.stroke..color=Colors.blueAccent);
       }
    }
    
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant ElementsPainter oldDelegate) => true;
}
