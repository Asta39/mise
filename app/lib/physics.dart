import 'package:flutter/widgets.dart';
import 'package:forge2d/forge2d.dart' as f2;

/// Pixels per Box2D meter. A 40 px bubble is 2 m across.
const double kS = 20;

f2.Vector2 m(Offset p) => f2.Vector2(p.dx / kS, p.dy / kS);
Offset px(f2.Body b) => Offset(b.position.x * kS, b.position.y * kS);

f2.World newWorld([double gravity = 38]) => f2.World(gravity: f2.Vector2(0, gravity));

/// Static polyline (walls, bowls).
void addPolyline(f2.World w, List<Offset> pts, {double restitution = .25}) {
  final b = w.createBody(f2.BodyDef());
  for (var i = 0; i < pts.length - 1; i++) {
    b.createShape(
      f2.Segment(point1: m(pts[i]), point2: m(pts[i + 1])),
      f2.ShapeDef(material: f2.SurfaceMaterial(friction: .4, restitution: restitution)),
    );
  }
}

f2.Body addBall(f2.World w, Offset p, double r, {double restitution = .55, Offset velocity = Offset.zero}) {
  final b = w.createBody(f2.BodyDef(
    type: f2.BodyType.dynamic,
    position: m(p),
    linearVelocity: f2.Vector2(velocity.dx / kS, velocity.dy / kS),
    linearDamping: .08,
    angularDamping: .3,
  ));
  b.createShape(
    f2.Circle(radius: r / kS),
    f2.ShapeDef(density: 1, material: f2.SurfaceMaterial(friction: .35, restitution: restitution)),
  );
  return b;
}
