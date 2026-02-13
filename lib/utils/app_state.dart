import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/drawing_elements.dart';
import '../models/pdf_document_model.dart';
import '../models/custom_symbol.dart';

class AppState extends ChangeNotifier {
  PdfDocumentModel? document;
  int totalPages = 0;
  List<CustomSymbol> savedSymbols = [];
  List<String> recentFiles = [];
  List<Color> recentColors = [];
  
  // Editor State
  int currentPageIndex = 0;
  DrawingElementType currentTool = DrawingElementType.hand;
  CustomSymbol? selectedSymbol;
  double currentSymbolRotation = 0.0; // In radians
  Color currentColor = Colors.black;
  double currentStrokeWidth = 3.0;
  double currentTextSize = 26.0;
  bool isTextBold = false;
  bool isAutoIncrementEnabled = false;
  String lastTextValue = "";
  bool isSnappingEnabled = true;
  double snappingSensitivity = 3.0;
  bool isSmartGuidesEnabled = true;
  bool isOrthogonalLinesEnabled = true;
  bool isAutoPanEnabled = true;
  bool isSymbolSnappingEnabled = true;
  DrawingElementType? _previousTool;
  
  // History for Undo/Redo (Per page)
  final Map<int, List<List<DrawingElement>>> _history = {};
  final Map<int, int> _historyIndex = {};

  AppState() {
    _loadSymbols();
    _loadRecentFiles();
    _loadRecentColors();
    _loadSettings();
  }

  void setAutoPanEnabled(bool val) {
    isAutoPanEnabled = val;
    notifyListeners();
    _saveSettings();
  }

  void enableAutoPan() {
    if (!isAutoPanEnabled || currentTool == DrawingElementType.hand) return;
    _previousTool = currentTool;
    currentTool = DrawingElementType.hand;
    notifyListeners();
  }

  void disableAutoPan() {
    if (_previousTool != null) {
      currentTool = _previousTool!;
      _previousTool = null;
      notifyListeners();
    }
  }

  // Expose notifyListeners safely
  void refresh() {
    notifyListeners();
  }

  Future<void> _saveSettings() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/user_settings.json');
    await file.writeAsString(jsonEncode({
      'currentStrokeWidth': currentStrokeWidth,
      'currentTextSize': currentTextSize,
      'isAutoPanEnabled': isAutoPanEnabled,
      'isSymbolSnappingEnabled': isSymbolSnappingEnabled,
    }));
  }

  Future<void> _loadSettings() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/user_settings.json');
    if (await file.exists()) {
      try {
        final content = await file.readAsString();
        final data = jsonDecode(content);
        currentStrokeWidth = data['currentStrokeWidth']?.toDouble() ?? 3.0;
        currentTextSize = data['currentTextSize']?.toDouble() ?? 26.0;
        isAutoPanEnabled = data['isAutoPanEnabled'] ?? true;
        isSymbolSnappingEnabled = data['isSymbolSnappingEnabled'] ?? true;
        notifyListeners();
      } catch (e) {
        debugPrint("Error loading settings: $e");
      }
    }
  }

  void setSymbolSnappingEnabled(bool val) {
    isSymbolSnappingEnabled = val;
    notifyListeners();
    _saveSettings();
  }

  void setStrokeWidth(double val) {
    currentStrokeWidth = val;
    notifyListeners();
    _saveSettings();
  }

  void setTextSize(double val) {
    currentTextSize = val;
    notifyListeners();
    _saveSettings();
  }

  Future<void> addRecentColor(Color color) async {
    if (recentColors.contains(color)) {
      recentColors.remove(color);
    }
    recentColors.insert(0, color);
    if (recentColors.length > 10) {
      recentColors = recentColors.sublist(0, 10);
    }
    await _saveRecentColors();
    notifyListeners();
  }
  
  Future<void> _saveRecentColors() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/recent_colors.json');
    await file.writeAsString(jsonEncode(recentColors.map((c) => c.toARGB32()).toList()));
  }

  Future<void> _loadRecentColors() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/recent_colors.json');
    if (await file.exists()) {
       try {
         String content = await file.readAsString();
         List<dynamic> list = jsonDecode(content);
         recentColors = list.map((v) => Color(v)).toList();
         notifyListeners();
       } catch (e) {
         debugPrint("Error loading recent colors: $e");
       }
    }
  }

  Future<void> pickPdf() async {
    FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );

    if (result != null && result.files.single.path != null) {
      await openFile(result.files.single.path!);
    }
  }

  Future<void> openFile(String path) async {
    if (!await File(path).exists()) {
      recentFiles.remove(path);
      await _saveRecentFiles();
      notifyListeners();
      return;
    }

    // Determine total pages
    int count = 0;
    final bytes = await File(path).readAsBytes();
    await for (final _ in Printing.raster(bytes, dpi: 1)) {
       count++;
    }
    totalPages = count;

    document = PdfDocumentModel(
      filePath: path, 
      annotations: [], 
      virtualPageMapping: List.generate(count, (i) => i),
    );
    currentPageIndex = 0;
    _history.clear();
    _historyIndex.clear();
    
    // Update recent files
    recentFiles.remove(path);
    recentFiles.insert(0, path);
    if (recentFiles.length > 10) {
      recentFiles = recentFiles.sublist(0, 10);
    }
    await _saveRecentFiles();

    await _loadDocumentState(path);
    notifyListeners();
  }

  Future<void> _saveRecentFiles() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/recent_files.json');
    await file.writeAsString(jsonEncode(recentFiles));
  }

  Future<void> _loadRecentFiles() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/recent_files.json');
    if (await file.exists()) {
      try {
        String content = await file.readAsString();
        recentFiles = List<String>.from(jsonDecode(content));
        notifyListeners();
      } catch (e) {
        debugPrint("Error loading recent files: $e");
      }
    }
  }

  void closeDocument() {
    document = null;
    totalPages = 0;
    _history.clear();
    _historyIndex.clear();
    notifyListeners();
  }

  void changePage(int index) {
    if (index >= 0 && index < totalPages) {
      currentPageIndex = index;
      notifyListeners();
    }
  }

  void addAnotherPage() {
    if (document == null) return;
    // Add a page with the same background as current but no elements
    int originalIndex = document!.virtualPageMapping[currentPageIndex];
    document!.virtualPageMapping.add(originalIndex);
    totalPages = document!.virtualPageMapping.length;
    currentPageIndex = totalPages - 1;
    notifyListeners();
    _saveDocumentState();
  }

  void makeCopyOfPage() {
    if (document == null) return;
    // Add a page with same background AND same elements
    int originalIndex = document!.virtualPageMapping[currentPageIndex];
    int virtualSourceIndex = currentPageIndex;
    
    document!.virtualPageMapping.add(originalIndex);
    totalPages = document!.virtualPageMapping.length;
    int newVirtualIndex = totalPages - 1;

    // Copy elements
    var sourceElements = getCurrentPageElements();
    var serialized = sourceElements.map((e) => e.toJson()).toList();
    List<DrawingElement> deepCopy = serialized.map((e) => DrawingElement.fromJson(e)).toList();

    document!.annotations.add(PageAnnotation(
      pageIndex: newVirtualIndex, 
      elements: deepCopy,
    ));

    currentPageIndex = newVirtualIndex;
    notifyListeners();
    _saveDocumentState();
  }

  void deleteCurrentPage() {
    if (document == null || totalPages <= 1) return;

    int virtualIndexToDelete = currentPageIndex;
    
    // Remove annotations for this virtual page
    document!.annotations.removeWhere((ann) => ann.pageIndex == virtualIndexToDelete);
    
    // Adjust pageIndex for subsequent annotations
    for (var ann in document!.annotations) {
      if (ann.pageIndex > virtualIndexToDelete) {
        ann.pageIndex--;
      }
    }

    // Adjust history for subsequent pages
    for (int i = virtualIndexToDelete + 1; i < totalPages; i++) {
       if (_history.containsKey(i)) {
         _history[i - 1] = _history[i]!;
         _historyIndex[i - 1] = _historyIndex[i]!;
       } else {
         _history.remove(i - 1);
         _historyIndex.remove(i - 1);
       }
    }
    _history.remove(totalPages - 1);
    _historyIndex.remove(totalPages - 1);

    // Remove from mapping
    document!.virtualPageMapping.removeAt(virtualIndexToDelete);
    totalPages = document!.virtualPageMapping.length;
    
    if (currentPageIndex >= totalPages) {
      currentPageIndex = totalPages - 1;
    }
    
    notifyListeners();
    _saveDocumentState();
  }

  List<DrawingElement> getCurrentPageElements() {
    if (document == null) {
      return [];
    }
    var pageAnn = document!.annotations.firstWhere(
      (element) => element.pageIndex == currentPageIndex,
      orElse: () {
         var newPage = PageAnnotation(pageIndex: currentPageIndex, elements: []);
         document!.annotations.add(newPage);
         return newPage;
      },
    );
    return pageAnn.elements;
  }
  
  void _pushHistory() {
    if (document == null) {
      return;
    }
    List<DrawingElement> currentElements = List.from(getCurrentPageElements());
    var serialized = currentElements.map((e) => e.toJson()).toList();
    List<DrawingElement> deepCopy = serialized.map((e) => DrawingElement.fromJson(e)).toList();

    if (!_history.containsKey(currentPageIndex)) {
      _history[currentPageIndex] = [];
      _historyIndex[currentPageIndex] = -1;
    }

    int currentIndex = _historyIndex[currentPageIndex]!;
    if (currentIndex < _history[currentPageIndex]!.length - 1) {
      _history[currentPageIndex] = _history[currentPageIndex]!.sublist(0, currentIndex + 1);
    }

    _history[currentPageIndex]!.add(deepCopy);
    _historyIndex[currentPageIndex] = _historyIndex[currentPageIndex]! + 1;
  }

  void addElement(DrawingElement element) {
    _pushHistory(); 
    var pageAnn = document!.annotations.firstWhere(
      (e) => e.pageIndex == currentPageIndex,
      orElse: () {
         var newPage = PageAnnotation(pageIndex: currentPageIndex, elements: []);
         document!.annotations.add(newPage);
         return newPage;
      },
    );
    pageAnn.elements.add(element);

    if (element is TextElement) {
       lastTextValue = element.text;
       if (isAutoIncrementEnabled) {
          lastTextValue = _incrementText(element.text);
       }
    }

    notifyListeners();
    _saveDocumentState();
  }

  String _incrementText(String text) {
    final regex = RegExp(r'(\d+)(?=\D*$)');
    final match = regex.allMatches(text).lastOrNull;
    if (match != null) {
      String numberStr = match.group(0)!;
      int number = int.parse(numberStr);
      String incremented = (number + 1).toString().padLeft(numberStr.length, '0');
      
      return text.replaceRange(match.start, match.end, incremented);
    }
    return text;
  }
  
  void finishCurrentAction() {
     _saveDocumentState();
  }

  void undo() {
    if (!_history.containsKey(currentPageIndex)) {
      return;
    }
    int idx = _historyIndex[currentPageIndex]!;
    if (idx >= 0) {
       var pageAnn = document!.annotations.firstWhere((e) => e.pageIndex == currentPageIndex);
       pageAnn.elements = _history[currentPageIndex]![idx];
       _historyIndex[currentPageIndex] = idx - 1;
       notifyListeners();
       _saveDocumentState();
    }
  }
  
  void redo() {
    if (!_history.containsKey(currentPageIndex)) {
      return;
    }
    int idx = _historyIndex[currentPageIndex]!;
    if (idx < _history[currentPageIndex]!.length - 1) {
       var pageAnn = document!.annotations.firstWhere((e) => e.pageIndex == currentPageIndex);
       pageAnn.elements = _history[currentPageIndex]![idx + 1];
       _historyIndex[currentPageIndex] = idx + 1;
       notifyListeners();
       _saveDocumentState();
    }
  }

  void clearPage() {
    if (document == null) {
      recentFiles.clear();
      _saveRecentFiles();
      notifyListeners();
      return;
    }
    _pushHistory();
    var pageAnn = document!.annotations.firstWhere(
      (e) => e.pageIndex == currentPageIndex, 
      orElse: () => PageAnnotation(pageIndex: currentPageIndex, elements: [])
    );
    pageAnn.elements.clear();
    notifyListeners();
    _saveDocumentState();
  }

  Future<void> _saveDocumentState() async {
    if (document == null) {
      return;
    }
    final directory = await getApplicationDocumentsDirectory();
    final fileId = File(document!.filePath).uri.pathSegments.last;
    final file = File('${directory.path}/$fileId.json');
    await file.writeAsString(jsonEncode(document!.toJson()));
  }

  Future<void> _loadDocumentState(String pdfPath) async {
    final directory = await getApplicationDocumentsDirectory();
    final fileId = File(pdfPath).uri.pathSegments.last;
    final file = File('${directory.path}/$fileId.json');
    
    if (await file.exists()) {
      try {
        String content = await file.readAsString();
        var json = jsonDecode(content);
        var loadedDoc = PdfDocumentModel.fromJson(json);
        document!.annotations = loadedDoc.annotations;
        if (loadedDoc.virtualPageMapping.isNotEmpty) {
          document!.virtualPageMapping = loadedDoc.virtualPageMapping;
          totalPages = document!.virtualPageMapping.length;
        }
      } catch (e) {
        debugPrint("Error loading state: $e");
      }
    }
  }

  Future<void> saveSymbol(CustomSymbol symbol) async {
    savedSymbols.add(symbol);
    await _persistSymbols();
    notifyListeners();
  }

  Future<void> updateSymbol(CustomSymbol symbol) async {
    int index = savedSymbols.indexWhere((s) => s.id == symbol.id);
    if (index != -1) {
      savedSymbols[index] = symbol;
      await _persistSymbols();
      notifyListeners();
    }
  }
  
  Future<void> deleteSymbol(String id) async {
    savedSymbols.removeWhere((s) => s.id == id);
    await _persistSymbols();
    notifyListeners();
  }

  Future<void> _persistSymbols() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/custom_symbols.json');
    await file.writeAsString(jsonEncode(savedSymbols.map((e) => e.toJson()).toList()));
  }

  Future<void> _loadSymbols() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/custom_symbols.json');
    if (await file.exists()) {
       try {
         String content = await file.readAsString();
         List<dynamic> list = jsonDecode(content);
         savedSymbols = list.map((e) => CustomSymbol.fromJson(e)).toList();
         notifyListeners();
       } catch (e) {
         debugPrint("Error loading symbols: $e");
       }
    }
  }

  Future<void> exportPdf(BuildContext context) async {
    if (document == null) {
      return;
    }
    
    showDialog(context: context, barrierDismissible: false, builder: (ctx) => const Center(child: CircularProgressIndicator()));

    try {
      final pdf = pw.Document();
      final fileBytes = await File(document!.filePath).readAsBytes();
      
      final images = <String, pw.MemoryImage>{};
      var currentAnn = document!.annotations.firstWhere(
        (e) => e.pageIndex == currentPageIndex, 
        orElse: () => PageAnnotation(pageIndex: currentPageIndex, elements: [])
      );
      
      for (var e in currentAnn.elements) {
        await _collectImages(e, images);
      }

      bool pageAdded = false;
      int originalPageIndex = document!.virtualPageMapping[currentPageIndex];
      await for (final pageRaster in Printing.raster(fileBytes, pages: [originalPageIndex], dpi: 144)) {
         final pngBytes = await pageRaster.toPng();
         final image = pw.MemoryImage(pngBytes);
         
         final pageSize = pw_pdf.PdfPageFormat(pageRaster.width.toDouble(), pageRaster.height.toDouble());

         pdf.addPage(
            pw.Page(
              pageFormat: pageSize,
              build: (pw.Context context) {
                debugPrint("Exporting page $currentPageIndex with ${currentAnn.elements.length} elements");
                return pw.SizedBox(
                  width: pageSize.width,
                  height: pageSize.height,
                  child: pw.Stack(
                    children: [
                      pw.Image(image, fit: pw.BoxFit.fill),
                      ...currentAnn.elements.map((e) => _convertElementToPdfWidget(e, images: images, pageSize: pageSize)),
                    ]
                  ),
                );
              }
            )
         );
         pageAdded = true;
      }

      if (!pageAdded) {
        throw Exception("Could not rasterize page $currentPageIndex. The page index might be invalid.");
      }

      if (context.mounted) {
        Navigator.pop(context); // Close loading
      }

      final pdfBytes = await pdf.save();
      debugPrint("PDF saved to bytes, length: ${pdfBytes.length}");

      final originalName = File(document!.filePath).uri.pathSegments.last;
      final pageSuffix = "_page_${currentPageIndex + 1}";
      final defaultName = originalName.toLowerCase().endsWith('.pdf') 
          ? originalName.replaceRange(originalName.length - 4, null, '$pageSuffix.pdf')
          : '$originalName$pageSuffix.pdf';

      if (Platform.isAndroid || Platform.isIOS) {
        final directory = await getTemporaryDirectory();
        final file = File('${directory.path}/$defaultName');
        await file.writeAsBytes(pdfBytes);
        // ignore: deprecated_member_use
        await Share.shareXFiles([XFile(file.path)], text: 'Here is your exported PDF (Page ${currentPageIndex + 1})');
      } else {
        String? outputFile = await FilePicker.platform.saveFile(
          dialogTitle: 'Save Exported PDF Page',
          fileName: defaultName,
          allowedExtensions: ['pdf'],
          type: FileType.custom,
        );

        if (outputFile != null) {
          final file = File(outputFile);
          await file.writeAsBytes(pdfBytes);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Saved page ${currentPageIndex + 1} successfully!")));
          }
        }
      }

    } catch (e) {
      if (context.mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      debugPrint(e.toString());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error exporting: $e")));
      }
    }
  }

  Future<void> _collectImages(DrawingElement e, Map<String, pw.MemoryImage> images) async {
    if (e is ImageElement) {
      if (!images.containsKey(e.imagePath)) {
        final file = File(e.imagePath);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          images[e.imagePath] = pw.MemoryImage(bytes);
        }
      }
    } else if (e is SymbolElement) {
      for (var sub in e.elements) {
        await _collectImages(sub, images);
      }
    }
  }

  pw.Widget _convertElementToPdfWidget(DrawingElement e, {
    Map<String, pw.MemoryImage>? images, 
    pw_pdf.PdfPageFormat? pageSize,
    double? localWidth,
    double? localHeight,
  }) {
    final color = pw_pdf.PdfColor.fromInt(e.color.toARGB32());
    
    if (e is StrokeElement || e is LineElement) {
       pw.Widget paint = pw.CustomPaint(
           painter: (canvas, size) {
             if (e is StrokeElement && e.isEraser) {
               return;
             }
             canvas.saveContext();
             
             // Flip Y to match Flutter (top-down)
             final flipMatrix = Matrix4.translationValues(0, size.y, 0)
               ..multiply(Matrix4.diagonal3Values(1, -1, 1));
             canvas.setTransform(flipMatrix);
             
             if (localWidth != null && localHeight != null) {
                // We are inside a symbol stack, shift origin from top-left to center
                final shiftMatrix = Matrix4.translationValues(localWidth / 2, localHeight / 2, 0);
                canvas.setTransform(flipMatrix * shiftMatrix);
             }
             
             canvas.setColor(color);
             canvas.setLineWidth(e.strokeWidth);
             if (e is StrokeElement) {
                if (e.points.isNotEmpty) {
                  canvas.moveTo(e.points.first.dx, e.points.first.dy);
                  for (var p in e.points) {
                    canvas.lineTo(p.dx, p.dy);
                  }
                }
             } else if (e is LineElement) {
                canvas.drawLine(e.start.dx, e.start.dy, e.end.dx, e.end.dy);
             }
             canvas.strokePath();
             canvas.restoreContext();
           }
       );
       
       if (localWidth == null) {
          return pw.Positioned.fill(child: paint);
       } else {
          return pw.SizedBox(width: localWidth, height: localHeight, child: paint);
       }
    }
    
    pw.Widget content;
    if (e is TextElement) {
       content = pw.Text(e.text, style: pw.TextStyle(
           color: color, 
           fontSize: e.fontSize,
           fontWeight: e.isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
       ));
    } else if (e is RectangleElement) {
        content = pw.Container(
            width: e.width.abs(),
            height: e.height.abs(),
            decoration: pw.BoxDecoration(
                border: pw.Border.all(color: color, width: e.strokeWidth),
            ),
        );
    } else if (e is CircleElement) {
        content = pw.Container(
            width: e.radius * 2,
            height: e.radius * 2,
            decoration: pw.BoxDecoration(
                shape: pw.BoxShape.circle,
                border: pw.Border.all(color: color, width: e.strokeWidth),
            ),
        );
    } else if (e is ImageElement) {
        if (images != null && images.containsKey(e.imagePath)) {
            content = pw.Image(images[e.imagePath]!, width: e.width, height: e.height);
        } else {
            content = pw.SizedBox(width: e.width, height: e.height);
        }
    } else if (e is SymbolElement) {
        double symW = 100, symH = 100;
        try {
          final base = savedSymbols.firstWhere((s) => s.id == e.symbolId);
          symW = base.width;
          symH = base.height;
        } catch (_) {}

        content = pw.SizedBox(
          width: symW,
          height: symH,
          child: pw.Transform(
            // Rotate and scale around the center of the symbol's SizedBox
            transform: Matrix4.translationValues(symW / 2, symH / 2, 0)
              ..rotateZ(e.rotation)
              ..scale(e.scale, e.scale, 1.0)
              ..translate(-symW / 2, -symH / 2, 0),
            child: pw.Stack(
              children: e.elements.map((sub) => _convertElementToPdfWidget(
                sub, 
                images: images, 
                pageSize: pageSize,
                localWidth: symW,
                localHeight: symH,
              )).toList(),
            ),
          ),
        );
    } else {
        return pw.Container();
    }

    double left = 0, top = 0;
    if (e is TextElement) { 
      left = e.position.dx; 
      top = e.position.dy; 
    }
    else if (e is RectangleElement) { 
      left = e.width < 0 ? e.position.dx + e.width : e.position.dx; 
      top = e.height < 0 ? e.position.dy + e.height : e.position.dy; 
    }
    else if (e is CircleElement) { 
      left = e.center.dx - e.radius; 
      top = e.center.dy - e.radius; 
    }
    else if (e is ImageElement) { 
      left = e.position.dx; 
      top = e.position.dy; 
    }
    else if (e is SymbolElement) { 
        double symW = 100, symH = 100;
        try {
          final base = savedSymbols.firstWhere((s) => s.id == e.symbolId);
          symW = base.width;
          symH = base.height;
        } catch (_) {}
      left = e.position.dx - symW / 2; 
      top = e.position.dy - symH / 2; 
    }

    if (localWidth != null && localHeight != null) {
       left += localWidth / 2;
       top += localHeight / 2;
    }

    return pw.Positioned(
        left: left,
        top: top,
        child: (e is! SymbolElement && e.rotation != 0) 
            ? pw.Transform.rotate(child: content, angle: e.rotation)
            : content,
    );
  }
}