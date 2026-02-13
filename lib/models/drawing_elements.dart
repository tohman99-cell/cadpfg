import 'package:flutter/material.dart';

enum DrawingElementType { stroke, line, text, symbol, eraser, rectangle, circle, move, rotate, rubber, hand, extract, eyedropper }

abstract class DrawingElement {
  String id;
  DrawingElementType type;
  Color color;
  double strokeWidth;
  double rotation; // Radians

  DrawingElement({
    required this.id,
    required this.type,
    required this.color,
    required this.strokeWidth,
    this.rotation = 0.0,
  });

  Map<String, dynamic> toJson();

  factory DrawingElement.fromJson(Map<String, dynamic> json) {
    switch (DrawingElementType.values[json['type']]) {
      case DrawingElementType.stroke:
      case DrawingElementType.rubber: 
        return StrokeElement.fromJson(json);
      case DrawingElementType.line:
        return LineElement.fromJson(json);
      case DrawingElementType.text:
        return TextElement.fromJson(json);
      case DrawingElementType.symbol:
        return SymbolElement.fromJson(json);
      case DrawingElementType.rectangle:
        return RectangleElement.fromJson(json);
      case DrawingElementType.circle:
        return CircleElement.fromJson(json);
      case DrawingElementType.extract:
        return ImageElement.fromJson(json);
      default:
        throw UnimplementedError("Unknown element type: ${json['type']}");
    }
  }
}

class ImageElement extends DrawingElement {
  String imagePath; // Local path to the saved PNG
  Offset position;
  double width;
  double height;

  ImageElement({
    required super.id,
    required this.imagePath,
    required this.position,
    required this.width,
    required this.height,
    super.rotation,
  }) : super(type: DrawingElementType.extract, color: Colors.white, strokeWidth: 0);

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.index,
        'imagePath': imagePath,
        'rotation': rotation,
        'position': {'dx': position.dx, 'dy': position.dy},
        'width': width,
        'height': height,
      };

  factory ImageElement.fromJson(Map<String, dynamic> json) {
    return ImageElement(
      id: json['id'],
      imagePath: json['imagePath'],
      rotation: json['rotation'] ?? 0.0,
      position: Offset(json['position']['dx'], json['position']['dy']),
      width: json['width'],
      height: json['height'],
    );
  }
}

class StrokeElement extends DrawingElement {
  List<Offset> points;
  bool isEraser;

  StrokeElement({
    required super.id,
    required super.color,
    required super.strokeWidth,
    required this.points,
    super.rotation,
    this.isEraser = false,
  }) : super(type: isEraser ? DrawingElementType.rubber : DrawingElementType.stroke);

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': isEraser ? DrawingElementType.rubber.index : DrawingElementType.stroke.index,
        'color': color.toARGB32(),
        'strokeWidth': strokeWidth,
        'rotation': rotation,
        'isEraser': isEraser,
        'points': points.map((p) => {'dx': p.dx, 'dy': p.dy}).toList(),
      };

  factory StrokeElement.fromJson(Map<String, dynamic> json) {
    bool isEraser = json['isEraser'] ?? false;
    if (json['type'] == DrawingElementType.rubber.index) isEraser = true;

    return StrokeElement(
      id: json['id'],
      color: Color(json['color']),
      strokeWidth: json['strokeWidth'],
      rotation: json['rotation'] ?? 0.0,
      isEraser: isEraser,
      points: (json['points'] as List)
          .map((p) => Offset(p['dx'], p['dy']))
          .toList(),
    );
  }
}

class LineElement extends DrawingElement {
  Offset start;
  Offset end;

  LineElement({
    required super.id,
    required super.color,
    required super.strokeWidth,
    required this.start,
    required this.end,
    super.rotation,
  }) : super(type: DrawingElementType.line);

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.index,
        'color': color.toARGB32(),
        'strokeWidth': strokeWidth,
        'rotation': rotation,
        'start': {'dx': start.dx, 'dy': start.dy},
        'end': {'dx': end.dx, 'dy': end.dy},
      };

  factory LineElement.fromJson(Map<String, dynamic> json) {
    return LineElement(
      id: json['id'],
      color: Color(json['color']),
      strokeWidth: json['strokeWidth'],
      rotation: json['rotation'] ?? 0.0,
      start: Offset(json['start']['dx'], json['start']['dy']),
      end: Offset(json['end']['dx'], json['end']['dy']),
    );
  }
}

class TextElement extends DrawingElement {
  String text;
  Offset position;
  double fontSize;
  bool isBold;

  TextElement({
    required super.id,
    required super.color,
    required this.text,
    required this.position,
    required this.fontSize,
    super.rotation,
    this.isBold = false,
  }) : super(type: DrawingElementType.text, strokeWidth: 1.0);

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.index,
        'color': color.toARGB32(),
        'text': text,
        'rotation': rotation,
        'position': {'dx': position.dx, 'dy': position.dy},
        'fontSize': fontSize,
        'isBold': isBold,
      };

  factory TextElement.fromJson(Map<String, dynamic> json) {
    return TextElement(
      id: json['id'],
      color: Color(json['color']),
      text: json['text'],
      rotation: json['rotation'] ?? 0.0,
      position: Offset(json['position']['dx'], json['position']['dy']),
      fontSize: json['fontSize'],
      isBold: json['isBold'] ?? false,
    );
  }
}

class SymbolElement extends DrawingElement {
  String symbolId; 
  Offset position;
  double scale;
  List<DrawingElement> elements; 

  SymbolElement({
    required super.id,
    required this.symbolId,
    required this.position,
    required this.scale,
    required this.elements,
    super.rotation,
  }) : super(type: DrawingElementType.symbol, color: Colors.black, strokeWidth: 1.0);

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.index,
        'symbolId': symbolId,
        'rotation': rotation,
        'position': {'dx': position.dx, 'dy': position.dy},
        'scale': scale,
        'elements': elements.map((e) => e.toJson()).toList(),
      };

  factory SymbolElement.fromJson(Map<String, dynamic> json) {
    return SymbolElement(
      id: json['id'],
      symbolId: json['symbolId'],
      rotation: json['rotation'] ?? 0.0,
      position: Offset(json['position']['dx'], json['position']['dy']),
      scale: json['scale'],
      elements: (json['elements'] as List)
          .map((e) => DrawingElement.fromJson(e))
          .toList(),
    );
  }
}

class RectangleElement extends DrawingElement {
  Offset position; // Top-left corner (before rotation)
  double width;
  double height;

  RectangleElement({
    required super.id,
    required super.color,
    required super.strokeWidth,
    required this.position,
    required this.width,
    required this.height,
    super.rotation,
  }) : super(type: DrawingElementType.rectangle);

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.index,
        'color': color.toARGB32(),
        'strokeWidth': strokeWidth,
        'rotation': rotation,
        'position': {'dx': position.dx, 'dy': position.dy},
        'width': width,
        'height': height,
      };

  factory RectangleElement.fromJson(Map<String, dynamic> json) {
    return RectangleElement(
      id: json['id'],
      color: Color(json['color']),
      strokeWidth: json['strokeWidth'],
      rotation: json['rotation'] ?? 0.0,
      position: Offset(json['position']['dx'], json['position']['dy']),
      width: json['width'],
      height: json['height'],
    );
  }
}

class CircleElement extends DrawingElement {
  Offset center;
  double radius;

  CircleElement({
    required super.id,
    required super.color,
    required super.strokeWidth,
    required this.center,
    required this.radius,
    super.rotation,
  }) : super(type: DrawingElementType.circle);

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.index,
        'color': color.toARGB32(),
        'strokeWidth': strokeWidth,
        'rotation': rotation,
        'center': {'dx': center.dx, 'dy': center.dy},
        'radius': radius,
      };

  factory CircleElement.fromJson(Map<String, dynamic> json) {
    return CircleElement(
      id: json['id'],
      color: Color(json['color']),
      strokeWidth: json['strokeWidth'],
      rotation: json['rotation'] ?? 0.0,
      center: Offset(json['center']['dx'], json['center']['dy']),
      radius: json['radius'],
    );
  }
}