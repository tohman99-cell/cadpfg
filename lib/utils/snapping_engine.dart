import 'dart:ui';
import '../models/drawing_elements.dart';

class SnapResult {
  final Offset snappedPoint;
  final List<LineElement> guides; // Using LineElement for convenience to represent visual guides

  SnapResult(this.snappedPoint, this.guides);
}

class SnappingEngine {
  static const double snapDistance = 15.0; // Pixels

  static Offset? snapToPoint(Offset current, List<DrawingElement> elements, {double snapDistance = 15.0}) {
    Offset? closest;
    double minDistance = snapDistance;

    for (var el in elements) {
      if (el is LineElement) {
        double dStart = (el.start - current).distance;
        if (dStart < minDistance) {
          minDistance = dStart;
          closest = el.start;
        }
        double dEnd = (el.end - current).distance;
        if (dEnd < minDistance) {
          minDistance = dEnd;
          closest = el.end;
        }
      } else if (el is StrokeElement) {
        if (el.points.isNotEmpty) {
          double dStart = (el.points.first - current).distance;
          if (dStart < minDistance) {
            minDistance = dStart;
            closest = el.points.first;
          }
          double dEnd = (el.points.last - current).distance;
          if (dEnd < minDistance) {
            minDistance = dEnd;
            closest = el.points.last;
          }
        }
      } else if (el is SymbolElement) {
        double d = (el.position - current).distance;
        if (d < minDistance) {
          minDistance = d;
          closest = el.position;
        }
      }
    }
    return closest;
  }
  
  // Checks for alignment with existing points (Start/End of lines)
  static SnapResult snapToGuides(Offset current, List<DrawingElement> elements, {double snapDistance = 15.0}) {
    double snappedX = current.dx;
    double snappedY = current.dy;
    bool snappedXFound = false;
    bool snappedYFound = false;
    List<LineElement> guides = [];

    // Collect all interesting points
    List<Offset> pointsOfInterest = [];
    for (var el in elements) {
      if (el is LineElement) {
        pointsOfInterest.add(el.start);
        pointsOfInterest.add(el.end);
      } else if (el is StrokeElement && el.points.isNotEmpty) {
        pointsOfInterest.add(el.points.first);
        pointsOfInterest.add(el.points.last);
      } else if (el is TextElement) {
         pointsOfInterest.add(el.position);
      } else if (el is RectangleElement) {
         pointsOfInterest.add(el.position);
         pointsOfInterest.add(el.position + Offset(el.width, el.height));
         pointsOfInterest.add(el.position + Offset(el.width, 0));
         pointsOfInterest.add(el.position + Offset(0, el.height));
      } else if (el is SymbolElement) {
         pointsOfInterest.add(el.position);
      }
    }

    double minDx = snapDistance;
    double minDy = snapDistance;

    // Check Vertical Alignment (Same X)
    for (var p in pointsOfInterest) {
       double diff = (p.dx - current.dx).abs();
       if (diff < minDx) {
         minDx = diff;
         snappedX = p.dx;
         snappedXFound = true;
       }
    }
    
    // Check Horizontal Alignment (Same Y)
    for (var p in pointsOfInterest) {
       double diff = (p.dy - current.dy).abs();
       if (diff < minDy) {
         minDy = diff;
         snappedY = p.dy;
         snappedYFound = true;
       }
    }

    Offset resultPoint = Offset(snappedX, snappedY);

    // Generate Guides
    if (snappedXFound) {
       for (var p in pointsOfInterest) {
          if ((p.dx - snappedX).abs() < 0.001) {
             guides.add(LineElement(
               id: "guide_v_${p.hashCode}", 
               color: const Color(0xFF00FF00), // Green
               strokeWidth: 1.0, 
               start: p, 
               end: Offset(p.dx, resultPoint.dy)
             ));
          }
       }
    }
    
    if (snappedYFound) {
       for (var p in pointsOfInterest) {
          if ((p.dy - snappedY).abs() < 0.001) {
             guides.add(LineElement(
               id: "guide_h_${p.hashCode}", 
               color: const Color(0xFF00FF00), 
               strokeWidth: 1.0, 
               start: p, 
               end: Offset(resultPoint.dx, p.dy)
             ));
          }
       }
    }

    return SnapResult(resultPoint, guides);
  }

  // Returns a point snapped to horizontal or vertical axis relative to start
  static Offset snapToAxis(Offset start, Offset current) {
    double dx = (current.dx - start.dx).abs();
    double dy = (current.dy - start.dy).abs();

    if (dx > dy) {
      // Horizontal
      return Offset(current.dx, start.dy);
    } else {
      // Vertical
      return Offset(start.dx, current.dy);
    }
  }
}