import 'drawing_elements.dart';

class CustomSymbol {
  String id;
  String name;
  List<DrawingElement> elements;
  double width;
  double height;

  CustomSymbol({
    required this.id,
    required this.name,
    required this.elements,
    this.width = 100,
    this.height = 100,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'width': width,
        'height': height,
        'elements': elements.map((e) => e.toJson()).toList(),
      };

  factory CustomSymbol.fromJson(Map<String, dynamic> json) {
    return CustomSymbol(
      id: json['id'],
      name: json['name'],
      width: json['width'],
      height: json['height'],
      elements: (json['elements'] as List)
          .map((e) => DrawingElement.fromJson(e))
          .toList(),
    );
  }
}
