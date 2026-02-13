import 'drawing_elements.dart';

class PageAnnotation {
  int pageIndex;
  List<DrawingElement> elements;
  // We don't save the image path in JSON as it's transient/cache
  
  PageAnnotation({
    required this.pageIndex,
    required this.elements,
  });

  Map<String, dynamic> toJson() => {
        'pageIndex': pageIndex,
        'elements': elements.map((e) => e.toJson()).toList(),
      };

  factory PageAnnotation.fromJson(Map<String, dynamic> json) {
    return PageAnnotation(
      pageIndex: json['pageIndex'],
      elements: (json['elements'] as List)
          .map((e) => DrawingElement.fromJson(e))
          .toList(),
    );
  }
}

class PdfDocumentModel {
  String filePath; // Path to original PDF
  List<PageAnnotation> annotations;
  List<int> virtualPageMapping; // Virtual Index -> Original PDF Page Index

  PdfDocumentModel({
    required this.filePath,
    required this.annotations,
    this.virtualPageMapping = const [],
  });

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'annotations': annotations.map((e) => e.toJson()).toList(),
        'virtualPageMapping': virtualPageMapping,
      };

  factory PdfDocumentModel.fromJson(Map<String, dynamic> json) {
    return PdfDocumentModel(
      filePath: json['filePath'],
      annotations: (json['annotations'] as List)
          .map((e) => PageAnnotation.fromJson(e))
          .toList(),
      virtualPageMapping: List<int>.from(json['virtualPageMapping'] ?? []),
    );
  }
}
