import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../utils/app_state.dart';
import '../models/drawing_elements.dart'; // For ToolType enum
import '../models/custom_symbol.dart';
import 'drawing_canvas.dart';
import 'symbol_studio.dart';

class EditorScreen extends StatefulWidget {
  final AppState appState;

  const EditorScreen({super.key, required this.appState});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final TransformationController _transformationController = TransformationController();
  Size _viewportSize = Size.zero;
  ui.Image? _currentPdfImage; // For extraction
  Size? _pdfImageSize;
  bool _showSnappingSlider = false;
  
  @override
  void initState() {
    super.initState();
    widget.appState.addListener(_redraw);
  }

  @override
  void dispose() {
    widget.appState.removeListener(_redraw);
    _transformationController.dispose();
    super.dispose();
  }

  void _redraw() {
    setState(() {});
  }

  void _zoomIn() {
    if (_viewportSize.isEmpty) {
      return;
    }
    final double currentScale = _transformationController.value.getMaxScaleOnAxis();
    if (currentScale >= 10.0) {
      return;
    }

    final Offset center = _viewportSize.center(Offset.zero);
    final Matrix4 currentMatrix = _transformationController.value;
    final Matrix4 translate = Matrix4.translationValues(center.dx, center.dy, 0);
    final Matrix4 scale = Matrix4.diagonal3Values(1.2, 1.2, 1);
    final Matrix4 translateInv = Matrix4.translationValues(-center.dx, -center.dy, 0);
    
    _transformationController.value = translate * scale * translateInv * currentMatrix;
  }

  void _zoomOut() {
    if (_viewportSize.isEmpty) {
      return;
    }
    final double currentScale = _transformationController.value.getMaxScaleOnAxis();
    if (currentScale <= 0.1) {
      return;
    }

    final Offset center = _viewportSize.center(Offset.zero);
    final Matrix4 currentMatrix = _transformationController.value;
    final Matrix4 translate = Matrix4.translationValues(center.dx, center.dy, 0);
    final Matrix4 scale = Matrix4.diagonal3Values(1/1.2, 1/1.2, 1);
    final Matrix4 translateInv = Matrix4.translationValues(-center.dx, -center.dy, 0);
    
    _transformationController.value = translate * scale * translateInv * currentMatrix;
  }

  void _resetZoom() {
    _transformationController.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.appState;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        leading: state.document != null ? IconButton(
          icon: const Icon(Icons.home),
          onPressed: () => state.closeDocument(),
          tooltip: "Back to Home",
        ) : null,
        title: InkWell(
          onTap: () => state.closeDocument(),
          child: const Text("PDF edit"),
        ),
        actions: [
          if (state.document != null) ...[
            PopupMenuButton(
              icon: Icon(Icons.settings, color: (state.isAutoPanEnabled || state.isSymbolSnappingEnabled) ? Colors.blue : Colors.grey),
              tooltip: "Settings",
              itemBuilder: (context) => <PopupMenuEntry<dynamic>>[
                PopupMenuItem(
                  enabled: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Settings", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      const Divider(),
                    ],
                  ),
                ),
                PopupMenuItem(
                  child: StatefulBuilder(
                    builder: (context, setStateItem) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(child: Text("Auto Panning", style: TextStyle(fontWeight: FontWeight.bold))),
                            Switch(
                              value: state.isAutoPanEnabled,
                              onChanged: (val) {
                                state.setAutoPanEnabled(val);
                                setStateItem(() {});
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                        const Text(
                          "Automatically switch to pan tool when two fingers are on the screen. Reverts when fingers are removed.",
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  child: StatefulBuilder(
                    builder: (context, setStateItem) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(child: Text("Symbol Snapping", style: TextStyle(fontWeight: FontWeight.bold))),
                            Switch(
                              value: state.isSymbolSnappingEnabled,
                              onChanged: (val) {
                                state.setSymbolSnappingEnabled(val);
                                setStateItem(() {});
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                        const Text(
                          "Snap newly placed symbols to the same horizontal or vertical level as previous symbols (using center points).",
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.add_to_photos),
                    title: const Text("Add another page"),
                    onTap: () {
                      Navigator.pop(context);
                      state.addAnotherPage();
                    },
                  ),
                ),
                PopupMenuItem(
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.copy),
                    title: const Text("Make a copy of the page"),
                    onTap: () {
                      Navigator.pop(context);
                      state.makeCopyOfPage();
                    },
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.delete_forever, color: Colors.red),
                    title: const Text("Delete current page", style: TextStyle(color: Colors.red)),
                    onTap: () {
                      Navigator.pop(context);
                      _showDeletePageDialog(state);
                    },
                  ),
                ),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.undo),
              onPressed: state.undo,
            ),
            IconButton(
              icon: const Icon(Icons.redo),
              onPressed: state.redo,
            ),
          ],
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: () {
               showDialog(context: context, builder: (ctx) => AlertDialog(
                 title: Text(state.document == null ? "Clear Recent Files?" : "Clear Page?"),
                 actions: [
                   TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
                   TextButton(onPressed: () {
                     state.clearPage();
                     Navigator.pop(ctx);
                   }, child: const Text("Clear")),
                 ]
               ));
            },
          ),
          if (state.document != null)
            IconButton(
              icon: const Icon(Icons.save),
              onPressed: () {
                   _showExportDialog();
              },
            ),
        ],
      ),
      body: state.document == null
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.picture_as_pdf, size: 80, color: Colors.blue),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: state.pickPdf,
                      icon: const Icon(Icons.file_open),
                      label: const Text("Open PDF File"),
                      style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16)),
                    ),
                    if (state.recentFiles.isNotEmpty) ...[
                      const SizedBox(height: 40),
                      const Text("Recent Files", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView.builder(
                          itemCount: state.recentFiles.length,
                          itemBuilder: (context, index) {
                            final path = state.recentFiles[index];
                            final fileName = path.split(Platform.pathSeparator).last;
                            return ListTile(
                              leading: const Icon(Icons.description),
                              title: Text(fileName),
                              subtitle: Text(path, maxLines: 1, overflow: TextOverflow.ellipsis),
                              onTap: () => state.openFile(path),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          : Column(
              children: [
                _buildTopToolbar(state),
                if (_showSnappingSlider) _buildSnappingSlider(state),
                Expanded(
                  child: InteractiveViewer(
                    transformationController: _transformationController,
                    panEnabled: true,
                    scaleEnabled: true,
                    minScale: 0.1,
                    maxScale: 10.0,
                    boundaryMargin: const EdgeInsets.all(double.infinity),
                    constrained: true,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        _viewportSize = constraints.biggest;
                        return Stack(
                          children: [
                            // Background
                            Positioned.fill(
                              child: PdfBackground(
                                filePath: state.document!.filePath,
                                pageNumber: state.document!.virtualPageMapping[state.currentPageIndex], 
                                onSizeCalculated: (size) {
                                  if (mounted && _pdfImageSize != size) {
                                    setState(() {
                                      _pdfImageSize = size;
                                    });
                                  }
                                },
                                onImageLoaded: (img) {
                                  if (mounted && _currentPdfImage != img) {
                                    setState(() {
                                      _currentPdfImage = img;
                                    });
                                  }
                                },
                              ),
                            ),
                            // Canvas
                            Positioned.fill(
                              child: DrawingCanvas(
                                appState: state,
                                size: constraints.biggest,
                                logicalSize: _pdfImageSize,
                                onSelectionComplete: _handleSymbolExtraction,
                                onColorPick: _handleColorPick,
                              ),
                            ),
                            // Page Navigation (Floating)
                            Positioned(
                              bottom: 80, 
                              left: 0, 
                              right: 0, 
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                   IconButton(
                                     icon: const Icon(Icons.chevron_left), 
                                     onPressed: state.currentPageIndex > 0 
                                       ? () => state.changePage(state.currentPageIndex - 1) 
                                       : null
                                   ),
                                   Text("Page ${state.currentPageIndex + 1} of ${state.totalPages}"),
                                   IconButton(
                                     icon: const Icon(Icons.chevron_right), 
                                     onPressed: state.currentPageIndex < state.totalPages - 1
                                       ? () => state.changePage(state.currentPageIndex + 1)
                                       : null
                                   ),
                                ],
                              ),
                            )
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: state.document == null ? null : _buildToolbar(state),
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
              // Zoom Controls
              IconButton(
                tooltip: "Zoom In",
                icon: const Icon(Icons.zoom_in),
                onPressed: _zoomIn,
              ),
            IconButton(
              tooltip: "Zoom Out",
              icon: const Icon(Icons.zoom_out),
              onPressed: _zoomOut,
            ),
            IconButton(
              tooltip: "Reset Zoom",
              icon: const Icon(Icons.restart_alt),
              onPressed: _resetZoom,
            ),
            const VerticalDivider(),
            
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
            
            // Auto-Increment (Swapped with Stroke Width)
            IconButton(
              tooltip: "Auto-Increment Numbers",
              icon: Icon(Icons.exposure_plus_1, color: state.isAutoIncrementEnabled ? Colors.blue : Colors.grey),
              onPressed: () {
                setState(() {
                  state.isAutoIncrementEnabled = !state.isAutoIncrementEnabled;
                });
              },
            ),

            // Snapping Settings (Swapped with Text Size)
            IconButton(
              tooltip: "Snapping Settings",
              icon: Icon(Icons.grid_3x3, color: state.isSnappingEnabled ? Colors.blue : Colors.grey),
              onPressed: () {
                setState(() {
                  _showSnappingSlider = !_showSnappingSlider;
                });
              },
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

            // Stroke Width (Line width) - (Position of Auto-Increment)
            TextButton.icon(
              onPressed: () => _showSizeDialog(state, isText: false),
              icon: const Icon(Icons.line_weight, size: 16),
              label: Text("${state.currentStrokeWidth.toInt()}px"),
            ),

            // Text Size - (Position of Snapping)
            TextButton.icon(
              onPressed: () => _showSizeDialog(state, isText: true),
              icon: const Icon(Icons.format_size, size: 16),
              label: Text("${state.currentTextSize.toInt()}px"),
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

            IconButton(
              tooltip: "Text",
              icon: Icon(Icons.text_fields, color: state.currentTool == DrawingElementType.text ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.text),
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
              tooltip: "Move",
              icon: Icon(Icons.pan_tool, color: state.currentTool == DrawingElementType.move ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.move),
            ),

            IconButton(
              tooltip: "Eraser",
              icon: Icon(Icons.delete_sweep, color: state.currentTool == DrawingElementType.eraser ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.eraser),
            ),

            IconButton(
              tooltip: "Hand / Pan",
              icon: Icon(Icons.open_with, color: state.currentTool == DrawingElementType.hand ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.hand),
            ),

            IconButton(
              tooltip: "Symbols",
              icon: Icon(Icons.star, color: state.currentTool == DrawingElementType.symbol ? Colors.blue : Colors.grey),
              onPressed: () => _showSymbolPicker(state),
            ),

             IconButton(
              tooltip: "Rubber",
              icon: Icon(Icons.auto_fix_normal, color: state.currentTool == DrawingElementType.rubber ? Colors.blue : Colors.grey),
              onPressed: () => setState(() => state.currentTool = DrawingElementType.rubber),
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
              ).toList(),
            ),
            if (state.recentColors.isNotEmpty) ...[
               const SizedBox(height: 16),
               const Text("Recent Colors", style: TextStyle(fontWeight: FontWeight.bold)),
               const SizedBox(height: 8),
               Wrap(
                 children: state.recentColors.map((c) => 
                    GestureDetector(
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
                 ).toList(),
               ),
            ],
            const SizedBox(height: 16),
            ElevatedButton.icon(
              icon: const Icon(Icons.colorize),
              label: const Text("Pick from PDF"),
              onPressed: () {
                Navigator.pop(ctx);
                setState(() {
                  state.currentTool = DrawingElementType.eyedropper;
                });
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Tap on the PDF to pick a color")));
                }
              },
            )
          ],
        ),
      ),
    ));
  }
  
    
  
        Future<void> _handleColorPick(Offset logicalPos) async {
  
    
  
      
  
    
  
           if (_currentPdfImage == null || _pdfImageSize == null) {
             return;
           }
  
    
  
      
  
    
  
           double imageScale = _currentPdfImage!.width / _pdfImageSize!.width;
  
    
  
      
  
    
  
           double imgX = logicalPos.dx * imageScale;
  
    
  
           double imgY = logicalPos.dy * imageScale;
  
    
  
      
  
    
  
           if (imgX < 0 || imgX >= _currentPdfImage!.width || imgY < 0 || imgY >= _currentPdfImage!.height) {
  
    
  
              return; 
  
    
  
           }
  
       
  
       try {
  
          final byteData = await _currentPdfImage!.toByteData(format: ui.ImageByteFormat.rawRgba);
  
          if (byteData == null) {
            return;
          }
  
          
  
          final pixels = byteData.buffer.asUint8List();
  
          int width = _currentPdfImage!.width;
  
          int x = imgX.toInt();
  
          int y = imgY.toInt();
  
          int index = (y * width + x) * 4;
  
          
  
          if (index < 0 || index + 3 >= pixels.length) {
            return;
          }
  
          
  
          int r = pixels[index];
  
          int g = pixels[index+1];
  
          int b = pixels[index+2];
          int a = pixels[index+3];
  
          
  
                  Color pickedColor = Color.fromARGB(a, r, g, b);
  
          
  
                  
  
          
  
                  await widget.appState.addRecentColor(pickedColor);
  
          
  
                  
  
          
  if (mounted) {
                  setState(() {
  
          
  
                     widget.appState.currentColor = pickedColor;
  
          
  
                     // Revert tool
  
          
  
          
  
             widget.appState.currentTool = DrawingElementType.stroke; 
  
          });
  }
  
          
  if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
  
             content: Row(children: [
  
                Container(width: 20, height: 20, color: pickedColor),
  
                const SizedBox(width: 8),
  
                const Text("Color Picked"),
  
             ])
  
          ));
  }
  
          
  
       } catch (e) {
  
          debugPrint("Pick color failed: $e");
  
       }
  
    }
  
  
  
    void _showSizeDialog(AppState state, {required bool isText}) {
  
  
     double val = isText ? state.currentTextSize : state.currentStrokeWidth;
     TextEditingController ctrl = TextEditingController(text: val.toInt().toString());
     
     showDialog(context: context, builder: (ctx) => AlertDialog(
       title: Text(isText ? "Text Size" : "Line Width"),
       content: Row(
         children: [
           Expanded(
             child: TextField(
               controller: ctrl,
               keyboardType: TextInputType.number,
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



  void _showSymbolPicker(AppState state) {
    // Basic symbol picker
    state.currentTool = DrawingElementType.symbol;
    showModalBottomSheet(context: context, builder: (ctx) {
       return SizedBox(
         height: 250,
         child: Column(
           children: [
             ListTile(
               leading: const Icon(Icons.add_box),
               title: const Text("Create New Vector Symbol"),
               onTap: () {
                   Navigator.pop(ctx);
                   Navigator.push(context, MaterialPageRoute(builder: (_) => SymbolStudioScreen(appState: state)));
               },
             ),
             Padding(
               padding: const EdgeInsets.symmetric(horizontal: 16.0),
               child: Row(
                 children: [
                   const Text("Rotation: ", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                   ...[0, 90, 180, 270].map((deg) {
                     final rad = deg * 3.14159 / 180.0;
                     final isSelected = (state.currentSymbolRotation - rad).abs() < 0.01;
                     return Padding(
                       padding: const EdgeInsets.symmetric(horizontal: 4.0),
                       child: ChoiceChip(
                         label: Text("$deg°", style: const TextStyle(fontSize: 10)),
                         selected: isSelected,
                         onSelected: (val) {
                           if (val) {
                             setState(() => state.currentSymbolRotation = rad);
                           }
                         },
                       ),
                     );
                   }),
                 ],
               ),
             ),
             const Divider(),
             Expanded(
               child: GridView.builder(
                 gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4),
                 itemCount: state.savedSymbols.length + 1,
                 itemBuilder: (ctx, i) {
                   if (i == 0) {
                     return Column(
                       children: [
                         IconButton(
                           icon: const Icon(Icons.crop_free, color: Colors.blue),
                           tooltip: "Extract from PDF",
                           onPressed: () {
                             Navigator.pop(ctx);
                             setState(() => state.currentTool = DrawingElementType.extract);
                             if (mounted) {
                               ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Draw a box around the symbol to extract")));
                             }
                           },
                         ),
                         const Text("Extract", style: TextStyle(fontSize: 10)),
                       ],
                     );
                   }
                   final symbol = state.savedSymbols[i-1];
                   return InkWell(
                     onTap: () {
                       state.selectedSymbol = symbol;
                       state.currentTool = DrawingElementType.symbol;
                       state.refresh();
                       Navigator.pop(ctx);
                     },
                                      onLongPress: () {
                                        showDialog(context: ctx, builder: (dialogCtx) => SimpleDialog(
                                          title: Text(symbol.name),
                                          children: [
                                            SimpleDialogOption(
                                              child: const Text("Edit Symbol Definition"),
                                              onPressed: () {
                                                Navigator.pop(dialogCtx); // Close dialog
                                                Navigator.pop(ctx); // Close sheet
                                                Navigator.push(context, MaterialPageRoute(builder: (_) => SymbolStudioScreen(
                                                  appState: state,
                                                  initialElements: symbol.elements,
                                                  onSave: (newElements) {
                                                     double minX=double.infinity, maxX=double.negativeInfinity;
                                                     double minY=double.infinity, maxY=double.negativeInfinity;
                                                     
                                                     if (newElements.isEmpty) {
                                                       minX=0; maxX=100; minY=0; maxY=100;
                                                     } else {
                                                       for(var e in newElements) {
                                                          if (e is StrokeElement && e.points.isNotEmpty) {
                                                             for(var p in e.points) {
                                                                if(p.dx<minX) {
                                                                  minX=p.dx;
                                                                }
                                                                if(p.dx>maxX) {
                                                                  maxX=p.dx;
                                                                }
                                                                if(p.dy<minY) {
                                                                  minY=p.dy;
                                                                }
                                                                if(p.dy>maxY) {
                                                                  maxY=p.dy;
                                                                }
                                                             }
                                                          } else if (e is TextElement) {
                                                             if (e.position.dx < minX) {
                                                               minX = e.position.dx;
                                                             }
                                                             if (e.position.dx + 50 > maxX) {
                                                               maxX = e.position.dx + 50;
                                                             }
                                                             if (e.position.dy < minY) {
                                                               minY = e.position.dy;
                                                             }
                                                             if (e.position.dy + 20 > maxY) {
                                                               maxY = e.position.dy + 20;
                                                             }
                                                          } else if (e is ImageElement) {
                                                             if (e.position.dx < minX) {
                                                               minX = e.position.dx;
                                                             }
                                                             if (e.position.dy < minY) {
                                                               minY = e.position.dy;
                                                             }
                                                             if (e.position.dx + e.width > maxX) {
                                                               maxX = e.position.dx + e.width;
                                                             }
                                                             if (e.position.dy + e.height > maxY) {
                                                               maxY = e.position.dy + e.height;
                                                             }
                                                          }
                                                       }
                                                       if (minX == double.infinity) { minX=0; maxX=100; minY=0; maxY=100; }
                                                     }
                       
                                                     CustomSymbol updated = CustomSymbol(
                                                       id: symbol.id,
                                                       name: symbol.name,
                                                       elements: newElements,
                                                       width: (maxX - minX).abs() + 20, // Add padding
                                                       height: (maxY - minY).abs() + 20,
                                                     );
                                                     state.updateSymbol(updated);
                                                  },
                                                )));
                                              },
                                            ),
                                            SimpleDialogOption(
                                              child: const Text("Delete Symbol", style: TextStyle(color: Colors.red)),
                                              onPressed: () {
                                                 state.deleteSymbol(symbol.id);
                                                 Navigator.pop(dialogCtx);
                                                 Navigator.pop(ctx); 
                                              },
                                            )
                                          ],
                                        ));
                                      },                     child: Card(child: Center(child: Text(symbol.name))),
                   );
                 }
               ),
             ),
           ],
         ),
       );
    });
  }
  
  Future<void> _handleSymbolExtraction(Rect selectionRect) async {
     if (_currentPdfImage == null || _pdfImageSize == null) {
       return;
     }
     
     double imageScale = _currentPdfImage!.width / _pdfImageSize!.width;
     
     Rect sourceRect = Rect.fromLTWH(
       selectionRect.left * imageScale, 
       selectionRect.top * imageScale, 
       selectionRect.width * imageScale, 
       selectionRect.height * imageScale
     );
     
     sourceRect = sourceRect.intersect(Rect.fromLTWH(0, 0, _currentPdfImage!.width.toDouble(), _currentPdfImage!.height.toDouble()));
     
     if (sourceRect.width <= 0 || sourceRect.height <= 0) {
       return;
     }
     
     try {
       final recorder = ui.PictureRecorder();
       final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, sourceRect.width, sourceRect.height));
       
       canvas.translate(-sourceRect.left, -sourceRect.top);
       canvas.drawImage(_currentPdfImage!, Offset.zero, Paint());
       
       final picture = recorder.endRecording();
       final croppedImage = await picture.toImage(sourceRect.width.toInt(), sourceRect.height.toInt());
       
       final byteData = await croppedImage.toByteData(format: ui.ImageByteFormat.rawRgba);
       if (byteData == null) {
         return;
       }
       
       final pixels = byteData.buffer.asUint8List();
       for (int i = 0; i < pixels.length; i += 4) {
         int r = pixels[i];
         int g = pixels[i+1];
         int b = pixels[i+2];
         if (r > 240 && g > 240 && b > 240) {
           pixels[i+3] = 0; // Set Alpha to 0
         }
       }
       
       final transparentImage = await _createImageFromPixels(pixels, sourceRect.width.toInt(), sourceRect.height.toInt());
       final pngBytes = await transparentImage.toByteData(format: ui.ImageByteFormat.png);
       
       if (pngBytes == null) {
         return;
       }
       
       final dir = await getApplicationDocumentsDirectory();
       final filename = "symbol_${const Uuid().v4()}.png";
       final file = File('${dir.path}/$filename');
       await file.writeAsBytes(pngBytes.buffer.asUint8List());
       
       if (!mounted) {
         return;
       }

       TextEditingController nameCtrl = TextEditingController();
       await showDialog(context: context, builder: (ctx) => AlertDialog(
         title: const Text("Save Extracted Symbol"),
         content: TextField(
           controller: nameCtrl,
           decoration: const InputDecoration(labelText: "Symbol Name"),
         ),
         actions: [
           TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
           TextButton(onPressed: () {
             if (nameCtrl.text.isNotEmpty) {
                final symbol = CustomSymbol(
                  id: const Uuid().v4(),
                  name: nameCtrl.text,
                  width: selectionRect.width, 
                  height: selectionRect.height,
                  elements: [
                    ImageElement(
                      id: const Uuid().v4(),
                      imagePath: file.path,
                      position: Offset(-selectionRect.width/2, -selectionRect.height/2), 
                      width: selectionRect.width,
                      height: selectionRect.height,
                    )
                  ],
                );
                widget.appState.saveSymbol(symbol);
                Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Symbol Saved!")));
                }
             }
           }, child: const Text("Save")),
         ],
       ));
       
     } catch (e) {
       debugPrint("Extraction failed: $e");
       if (mounted) {
         ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Failed: $e")));
       }
     }
     
     if (mounted) {
       setState(() => widget.appState.currentTool = DrawingElementType.move);
     }
  }

  Future<ui.Image> _createImageFromPixels(Uint8List pixels, int width, int height) {
    final Completer<ui.Image> completer = Completer();
    ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888, (img) {
      completer.complete(img);
    });
    return completer.future;
  }

  void _showExportDialog() {
    widget.appState.exportPdf(context);
  }

  void _showDeletePageDialog(AppState state) {
    if (state.totalPages <= 1) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("Cannot Delete Page"),
          content: const Text("There is only one page, add another one before deleting this"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("OK"),
            ),
          ],
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Page"),
        content: Text("Are you sure you want to delete page ${state.currentPageIndex + 1}?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () {
              state.deleteCurrentPage();
              Navigator.pop(ctx);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text("Delete"),
          ),
        ],
      ),
    );
  }
}

class PdfBackground extends StatefulWidget {
  final String filePath;
  final int pageNumber;
  final Function(Size) onSizeCalculated;
  final Function(ui.Image)? onImageLoaded;

  const PdfBackground({super.key, required this.filePath, required this.pageNumber, required this.onSizeCalculated, this.onImageLoaded});

  @override
  State<PdfBackground> createState() => _PdfBackgroundState();
}

class _PdfBackgroundState extends State<PdfBackground> {
  ui.Image? pageImage;

  @override
  void initState() {
    super.initState();
    _loadPage();
  }

  @override
  void didUpdateWidget(covariant PdfBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNumber != widget.pageNumber || oldWidget.filePath != widget.filePath) {
      _loadPage();
    }
  }

  Future<void> _loadPage() async {
    final bytes = await File(widget.filePath).readAsBytes();
    try {
      await for (final page in Printing.raster(bytes, pages: [widget.pageNumber], dpi: 144)) {
         final img = await page.toImage();
         if (mounted) {
           setState(() {
             pageImage = img;
           });
         }
         widget.onSizeCalculated(Size(page.width.toDouble(), page.height.toDouble()));
         if (widget.onImageLoaded != null) {
           widget.onImageLoaded!(img);
         }
         break; // We only expect one page
      }
    } catch (e) {
      debugPrint("Error rendering PDF page: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    if (pageImage == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return SizedBox(
      width: double.infinity,
      height: double.infinity,
      child: RawImage(
        image: pageImage!,
        fit: BoxFit.contain, // Maintain aspect ratio
      ),
    );
  }
}