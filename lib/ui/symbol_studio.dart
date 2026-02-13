import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../models/drawing_elements.dart';
import '../models/custom_symbol.dart';
import '../models/pdf_document_model.dart';
import '../utils/app_state.dart';
import 'drawing_canvas.dart';

class SymbolStudioScreen extends StatefulWidget {
  final AppState appState; // Main app state for saving symbols
  final List<DrawingElement>? initialElements;
  final Function(List<DrawingElement>)? onSave;

  const SymbolStudioScreen({super.key, required this.appState, this.initialElements, this.onSave});

  @override
  State<SymbolStudioScreen> createState() => _SymbolStudioScreenState();
}

class _SymbolStudioScreenState extends State<SymbolStudioScreen> {
  late AppState tempState;
  final TextEditingController _nameController = TextEditingController();
  
  // Logical canvas size for symbol editing
  double canvasWidth = 200;
  double canvasHeight = 200;
  bool _showSnappingSlider = false;

  @override
  void initState() {
    super.initState();
    tempState = AppState();
    // Initialize a dummy document for the canvas to work
    tempState.document = PdfDocumentModel(filePath: "dummy_symbol_studio", annotations: [
      PageAnnotation(pageIndex: 0, elements: [])
    ]);
    tempState.currentPageIndex = 0;
    
    // Copy settings from main state
    tempState.currentStrokeWidth = widget.appState.currentStrokeWidth;
    tempState.currentColor = widget.appState.currentColor;
    tempState.isSnappingEnabled = widget.appState.isSnappingEnabled;
    tempState.snappingSensitivity = widget.appState.snappingSensitivity;
    tempState.isSmartGuidesEnabled = widget.appState.isSmartGuidesEnabled;
    tempState.isOrthogonalLinesEnabled = widget.appState.isOrthogonalLinesEnabled;

    if (widget.initialElements != null && widget.initialElements!.isNotEmpty) {
       // Calculate bounds of existing elements to size canvas
       Rect bounds = _calculateBounds(widget.initialElements!);
       
       // Add some padding (e.g. 20px on each side)
       double padding = 40.0;
       double w = bounds.width + padding;
       double h = bounds.height + padding;
       
       // Ensure min size
       if (w < 100) {
         w = 100;
       }
       if (h < 100) {
         h = 100;
       }
       
       canvasWidth = w;
       canvasHeight = h;

       // Center elements
       final shift = Offset(canvasWidth/2, canvasHeight/2);
       Offset elementsCenter = bounds.center; 
       Offset shiftVector = shift - elementsCenter;
       
       List<DrawingElement> loaded = widget.initialElements!.map((e) => _shiftElement(e, shiftVector)).toList();
       
       tempState.document!.annotations[0].elements = loaded;
    } else {
       canvasWidth = 200;
       canvasHeight = 200;
    }
    
    tempState.addListener(() => setState((){}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    tempState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.onSave != null ? "Edit Symbol Content" : "Create Custom Symbol"),
        actions: [
          IconButton(
            tooltip: "Canvas Size",
            icon: const Icon(Icons.aspect_ratio),
            onPressed: _showCanvasSizeDialog,
          ),
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: _saveSymbol,
          )
        ],
      ),
      body: Column(
        children: [
          if (widget.onSave == null)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: "Symbol Name",
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          _buildTopToolbar(tempState),
          if (_showSnappingSlider) ...[ _buildSnappingSlider(tempState) ],
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: Colors.grey)
              ),
              child: ClipRect(
                child: LayoutBuilder(
                   builder: (context, constraints) {
                     return DrawingCanvas(
                       appState: tempState,
                       size: constraints.biggest,
                       logicalSize: Size(canvasWidth, canvasHeight),
                       onColorPick: (val) {}, 
                     );
                   }
                ),
              ),
            ),
          ),
          _buildToolbar(tempState),
        ],
      ),
    );
  }

  Widget _buildTopToolbar(AppState state) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.grey[100],
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
           // Color Picker
            GestureDetector(
              onTap: () => _showColorPicker(state),
              child: Row(
                children: [
                  const Text("Color: "),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    width: 24, height: 24,
                    decoration: BoxDecoration(
                      color: state.currentColor,
                      border: Border.all(color: Colors.grey),
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            ),
            
            // Stroke Width
            TextButton.icon(
              onPressed: () => _showSizeDialog(state, isText: false),
              icon: const Icon(Icons.line_weight, size: 16),
              label: Text("${state.currentStrokeWidth.toInt()}px"),
            ),

            // Text Size
            TextButton.icon(
              onPressed: () => _showSizeDialog(state, isText: true),
              icon: const Icon(Icons.format_size, size: 16),
              label: Text("${state.currentTextSize.toInt()}px"),
            ),

            // Text Bold
            IconButton(
              tooltip: "Bold Text",
              icon: Icon(Icons.format_bold, color: state.isTextBold ? Colors.blue : Colors.grey),
              onPressed: () {
                setState(() {
                  state.isTextBold = !state.isTextBold;
                });
              },
            ),

            // Auto-Increment
            IconButton(
              tooltip: "Auto-Increment Numbers",
              icon: Icon(Icons.exposure_plus_1, color: state.isAutoIncrementEnabled ? Colors.blue : Colors.grey),
              onPressed: () {
                setState(() {
                  state.isAutoIncrementEnabled = !state.isAutoIncrementEnabled;
                });
              },
            ),

            // Snapping
            IconButton(
              tooltip: "Snapping Settings",
              icon: Icon(Icons.grid_3x3, color: state.isSnappingEnabled ? Colors.blue : Colors.grey),
              onPressed: () {
                setState(() {
                  _showSnappingSlider = !_showSnappingSlider;
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSnappingSlider(AppState state) {
    return Container(
      color: Colors.grey[200],
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              const Text("Snapping Range: ", style: TextStyle(fontSize: 12)),
              Expanded(
                child: Slider(
                  value: state.snappingSensitivity,
                  min: 0,
                  max: 50,
                  divisions: 50,
                  label: "${state.snappingSensitivity.toInt()} px",
                  onChanged: (val) {
                    setState(() {
                      state.snappingSensitivity = val;
                      if (val == 0) {
                        state.isSnappingEnabled = false;
                      } else {
                        state.isSnappingEnabled = true;
                      }
                    });
                  },
                ),
              ),
              Text("${state.snappingSensitivity.toInt()} px", style: const TextStyle(fontSize: 12)),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.close, size: 16),
                onPressed: () => setState(() => _showSnappingSlider = false),
              )
            ],
          ),
          const Divider(height: 1),
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text("Show Smart Guides", style: TextStyle(fontSize: 12)),
                  value: state.isSmartGuidesEnabled,
                  onChanged: (val) => setState(() => state.isSmartGuidesEnabled = val ?? true),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ),
              Expanded(
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text("Orthogonal Lines Only (H/V)", style: TextStyle(fontSize: 12)),
                  value: state.isOrthogonalLinesEnabled,
                  onChanged: (val) => setState(() => state.isOrthogonalLinesEnabled = val ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar(AppState state) {
    return BottomAppBar(
      height: 80,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: "Move",
              icon: Icon(Icons.pan_tool, color: state.currentTool == DrawingElementType.move ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.move),
            ),
            IconButton(
              tooltip: "Pencil",
              icon: Icon(Icons.edit, color: state.currentTool == DrawingElementType.stroke ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.stroke),
            ),
            IconButton(
              tooltip: "Line",
              icon: Icon(Icons.horizontal_rule, color: state.currentTool == DrawingElementType.line ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.line),
            ),
            IconButton(
              tooltip: "Text",
              icon: Icon(Icons.text_fields, color: state.currentTool == DrawingElementType.text ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.text),
            ),
            IconButton(
              tooltip: "Eraser",
              icon: Icon(Icons.delete_sweep, color: state.currentTool == DrawingElementType.eraser ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.eraser),
            ),
            IconButton(
              tooltip: "Rubber",
              icon: Icon(Icons.cleaning_services, color: state.currentTool == DrawingElementType.rubber ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.rubber),
            ),

            // More Tools Menu
            PopupMenuButton<DrawingElementType>(
              tooltip: "More Tools",
              icon: const Icon(Icons.apps),
              onSelected: (val) {
                setState(() => state.currentTool = val);
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: DrawingElementType.rectangle,
                  child: Row(children: [Icon(Icons.crop_square, color: state.currentTool == DrawingElementType.rectangle ? Colors.blue : Colors.grey), const SizedBox(width: 8), const Text("Rectangle")]),
                ),
                PopupMenuItem(
                  value: DrawingElementType.circle,
                  child: Row(children: [Icon(Icons.circle_outlined, color: state.currentTool == DrawingElementType.circle ? Colors.blue : Colors.grey), const SizedBox(width: 8), const Text("Circle")]),
                ),
                PopupMenuItem(
                  value: DrawingElementType.rotate,
                  child: Row(children: [Icon(Icons.rotate_right, color: state.currentTool == DrawingElementType.rotate ? Colors.blue : Colors.grey), const SizedBox(width: 8), const Text("Rotate")]),
                ),
              ],
            ),
            
            const VerticalDivider(),
             IconButton(
                icon: const Icon(Icons.undo),
                onPressed: state.undo,
             ),
             IconButton(
                icon: const Icon(Icons.redo),
                onPressed: state.redo,
             ),
          ],
        ),
      ),
    );
  }
  
  void _showColorPicker(AppState state) {
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text("Select Color"),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              children: [
                ...[
                  Colors.black, Colors.grey, Colors.white,
                  const Color(0xFFFF0000), // Pure Red
                  Colors.pink, Colors.purple,
                  Colors.deepPurple, Colors.indigo, Colors.blue,
                  Colors.lightBlue, Colors.cyan, Colors.teal,
                  Colors.green, Colors.lightGreen, Colors.lime,
                  Colors.yellow, Colors.amber, Colors.orange,
                  Colors.deepOrange, Colors.brown
                ].map((c) => 
                   GestureDetector(
                     key: ValueKey(c.toARGB32()),
                     onTap: () {
                       state.currentColor = c;
                       setState((){});
                       Navigator.pop(ctx);
                     },
                     child: Container(
                       width: 40, height: 40, 
                       margin: const EdgeInsets.all(4),
                       decoration: BoxDecoration(
                         color: c,
                         border: Border.all(color: Colors.grey[300]!),
                         borderRadius: BorderRadius.circular(4)
                       ),
                     ),
                   )
                ),
              ],
            ),
            if (state.recentColors.isNotEmpty) ...[
               const SizedBox(height: 16),
               const Text("Recent Colors", style: TextStyle(fontWeight: FontWeight.bold)),
               const SizedBox(height: 8),
               Wrap(
                 children: [
                   ...state.recentColors.map((c) => 
                      GestureDetector(
                        key: ValueKey("recent_${c.toARGB32()}"),
                        onTap: () {
                          state.currentColor = c;
                          setState((){});
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          width: 40, height: 40, 
                          margin: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: c,
                            border: Border.all(color: Colors.grey[300]!),
                            borderRadius: BorderRadius.circular(4)
                          ),
                        ),
                      )
                   ),
                 ],
               ),
            ],
          ],
        ),
      ),
    ));
  }

  void _showSizeDialog(AppState state, {required bool isText}) {
     double val = isText ? state.currentTextSize : state.currentStrokeWidth;
     TextEditingController ctrl = TextEditingController(text: val.toString());
     
     showDialog(context: context, builder: (ctx) => AlertDialog(
       title: Text(isText ? "Text Size" : "Line Width"),
       content: Row(
         children: [
           Expanded(
             child: TextField(
               controller: ctrl,
               keyboardType: const TextInputType.numberWithOptions(decimal: true),
               decoration: const InputDecoration(suffixText: "px"),
               onSubmitted: (_) {
                  double? n = double.tryParse(ctrl.text);
                  if (n != null) {
                    if (isText) {
                      state.setTextSize(n);
                    } else {
                      state.setStrokeWidth(n);
                    }
                    Navigator.pop(ctx);
                  }
               },
             ),
           ),
         ],
       ),
       actions: [
         TextButton(onPressed: ()=>Navigator.pop(ctx), child: const Text("Cancel")),
         TextButton(onPressed: () {
            double? n = double.tryParse(ctrl.text);
            if (n != null) {
              if (isText) {
                state.setTextSize(n);
              } else {
                state.setStrokeWidth(n);
              }
            }
            Navigator.pop(ctx);
         }, child: const Text("Set")),
       ],
     ));
  }

  void _showCanvasSizeDialog() {
    TextEditingController wCtrl = TextEditingController(text: canvasWidth.toInt().toString());
    TextEditingController hCtrl = TextEditingController(text: canvasHeight.toInt().toString());

    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text("Canvas Size"),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: wCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: "Width (px)"),
          ),
          TextField(
            controller: hCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: "Height (px)"),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
        TextButton(onPressed: () {
          double? w = double.tryParse(wCtrl.text);
          double? h = double.tryParse(hCtrl.text);
          if (w != null && h != null && w > 0 && h > 0) {
             double dx = (w - canvasWidth) / 2;
             double dy = (h - canvasHeight) / 2;
             
             setState(() {
               canvasWidth = w;
               canvasHeight = h;
               
               final elements = tempState.getCurrentPageElements();
               final shiftedElements = elements.map((e) => _shiftElement(e, Offset(dx, dy))).toList();
               
               tempState.document!.annotations[0].elements = shiftedElements;
               tempState.refresh();
             });
          }
          Navigator.pop(ctx);
        }, child: const Text("Apply")),
      ],
    ));
  }

  void _saveSymbol() {
    final elements = tempState.getCurrentPageElements();
    if (elements.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Draw something first")));
      return;
    }
    
    if (widget.onSave != null) {
       Rect bounds = _calculateBounds(elements);
       Offset center = bounds.center;
       List<DrawingElement> finalElements = elements.map((e) => _shiftElement(e, -center)).toList();
       
       widget.onSave!(finalElements);
       Navigator.pop(context);
       return;
    }

    if (_nameController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Please enter a name")));
      return;
    }
    
    Rect bounds = _calculateBounds(elements);
    Offset center = bounds.center;
    
    List<DrawingElement> centeredElements = elements.map((e) => _shiftElement(e, -center)).toList();

    final symbol = CustomSymbol(
      id: const Uuid().v4(),
      name: _nameController.text,
      elements: centeredElements, 
      width: bounds.width, 
      height: bounds.height,
    );

    widget.appState.saveSymbol(symbol);
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Symbol Saved!")));
  }
  
  Rect _calculateBounds(List<DrawingElement> elements) {
    if (elements.isEmpty) {
      return Rect.zero;
    }
    double minX = double.infinity, minY = double.infinity;
    double maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    
    for (var el in elements) {
      Rect b = _getBounds(el);
      if (b.left < minX) {
        minX = b.left;
      }
      if (b.top < minY) {
        minY = b.top;
      }
      if (b.right > maxX) {
        maxX = b.right;
      }
      if (b.bottom > maxY) {
        maxY = b.bottom;
      }
    }
    
    if (minX == double.infinity) {
      return Rect.zero;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }
  
  Rect _getBounds(DrawingElement el) {
    if (el is StrokeElement) {
       if (el.points.isEmpty) {
         return Rect.zero;
       }
       double minX = double.infinity, minY = double.infinity;
       double maxX = double.negativeInfinity, maxY = double.negativeInfinity;
       for (var p in el.points) {
         if (p.dx < minX) {
           minX = p.dx;
         }
         if (p.dy < minY) {
           minY = p.dy;
         }
         if (p.dx > maxX) {
           maxX = p.dx;
         }
         if (p.dy > maxY) {
           maxY = p.dy;
         }
       }
       return Rect.fromLTRB(minX, minY, maxX, maxY).inflate(el.strokeWidth/2);
    } else if (el is LineElement) {
       return Rect.fromPoints(el.start, el.end).inflate(el.strokeWidth/2);
    } else if (el is TextElement) {
       return Rect.fromLTWH(el.position.dx, el.position.dy, el.text.length * el.fontSize * 0.6, el.fontSize);
    } else if (el is RectangleElement) {
       return Rect.fromLTWH(el.position.dx, el.position.dy, el.width, el.height).inflate(el.strokeWidth/2);
    } else if (el is CircleElement) {
       return Rect.fromCircle(center: el.center, radius: el.radius).inflate(el.strokeWidth/2);
    } else if (el is SymbolElement) {
       return Rect.fromCenter(center: el.position, width: 50, height: 50);
    } else if (el is ImageElement) {
       return Rect.fromLTWH(el.position.dx, el.position.dy, el.width, el.height);
    }
    return Rect.zero;
  }
  
  DrawingElement _shiftElement(DrawingElement el, Offset delta) {
    var json = el.toJson();
    var newEl = DrawingElement.fromJson(json);
    
    if (newEl is StrokeElement) {
       newEl.points = newEl.points.map((p) => p + delta).toList();
    } else if (newEl is LineElement) {
       newEl.start += delta;
       newEl.end += delta;
    } else if (newEl is TextElement) {
       newEl.position += delta;
    } else if (newEl is RectangleElement) {
       newEl.position += delta;
    } else if (newEl is CircleElement) {
       newEl.center += delta;
    } else if (newEl is SymbolElement) {
       newEl.position += delta;
    } else if (newEl is ImageElement) {
       newEl.position += delta;
    }
    return newEl;
  }
}