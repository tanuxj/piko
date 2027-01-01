/// Text on a drawn path: the path is a few points on the frame (0..1 across, y down, stored flat as x, y
/// pairs in `TitleLook.path`) that a smooth curve passes through. The renderer (TitlePath.kt) runs the
/// text along that curve, in its middle, shrinking the text when the path is shorter than it.
library;

import 'dart:math' as math;

/// Most points a path keeps; a drawn stroke is simplified down to this.
const titlePathMaxPoints = 48;

/// Pieces each stretch between two points is cut into when the curve is drawn (as in TitlePath.kt).
const titlePathSteps = 10;

/// Shortest stroke (as a share of the frame's width and height) that makes a path.
const titlePathMinLength = .06;

/// True when [path] (x, y pairs) can be drawn: 2 to [titlePathMaxPoints] points on the frame.
bool titlePathValid(List<double> path) =>
    path.length.isEven &&
    path.length ~/ 2 >= 2 &&
    path.length ~/ 2 <= titlePathMaxPoints &&
    path.every((v) => v.isFinite && v >= 0 && v <= 1);

double _catmull(double a, double b, double c, double d, double t) {
  final t2 = t * t, t3 = t2 * t;
  return .5 *
      (2 * b +
          (c - a) * t +
          (2 * a - 5 * b + 4 * c - d) * t2 +
          (3 * b - a - 3 * c + d) * t3);
}

/// The smooth curve through [path] on a [w] x [h] picture, in its pixels: a Catmull-Rom spline whose
/// ends repeat, so it starts and stops on the first and last points. Same maths as TitlePath.curve.
List<(double, double)> titlePathCurve(List<double> path, double w, double h) {
  final pts = [
    for (var i = 0; i + 1 < path.length; i += 2) (path[i] * w, path[i + 1] * h),
  ];
  if (pts.length < 2) return pts;
  final out = <(double, double)>[];
  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = pts[math.max(0, i - 1)], p1 = pts[i], p2 = pts[i + 1];
    final p3 = pts[math.min(pts.length - 1, i + 2)];
    for (var s = 0; s < titlePathSteps; s++) {
      final t = s / titlePathSteps;
      out.add((
        _catmull(p0.$1, p1.$1, p2.$1, p3.$1, t),
        _catmull(p0.$2, p1.$2, p2.$2, p3.$2, t),
      ));
    }
  }
  out.add(pts.last);
  return out;
}

/// Length of a polyline.
double polylineLength(List<(double, double)> line) {
  var total = 0.0;
  for (var i = 1; i < line.length; i++) {
    total += math.sqrt(
      math.pow(line[i].$1 - line[i - 1].$1, 2) +
          math.pow(line[i].$2 - line[i - 1].$2, 2),
    );
  }
  return total;
}

/// The box (left, top, right, bottom) of a polyline.
(double, double, double, double) polylineBounds(List<(double, double)> line) {
  var l = double.infinity, t = double.infinity;
  var r = -double.infinity, b = -double.infinity;
  for (final (x, y) in line) {
    l = math.min(l, x);
    r = math.max(r, x);
    t = math.min(t, y);
    b = math.max(b, y);
  }
  return (l, t, r, b);
}

/// A finger stroke (points as shares of the frame, y down) as a path: kept on the frame and thinned out
/// (Douglas-Peucker, loosened until it fits [titlePathMaxPoints]) so the curve stays within a few
/// thousandths of the frame of what was drawn. Null when the stroke is too short to carry text.
List<double>? titlePathFromStroke(List<(double, double)> stroke) {
  final pts = [
    for (final (x, y) in stroke)
      if (x.isFinite && y.isFinite)
        (x.clamp(0.0, 1.0).toDouble(), y.clamp(0.0, 1.0).toDouble()),
  ];
  if (pts.length < 2 || polylineLength(pts) < titlePathMinLength) return null;
  List<(double, double)> simplify(double tolerance) {
    final keep = List<bool>.filled(pts.length, false)
      ..[0] = true
      ..[pts.length - 1] = true;
    void walk(int a, int b) {
      if (b - a < 2) return;
      final (ax, ay) = pts[a];
      final (bx, by) = pts[b];
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      var worst = -1.0;
      var at = -1;
      for (var i = a + 1; i < b; i++) {
        final (px, py) = pts[i];
        final t = len2 <= 0
            ? 0.0
            : (((px - ax) * dx + (py - ay) * dy) / len2).clamp(0.0, 1.0);
        final d = math.sqrt(
          math.pow(ax + dx * t - px, 2) + math.pow(ay + dy * t - py, 2),
        );
        if (d > worst) {
          worst = d;
          at = i;
        }
      }
      if (worst > tolerance) {
        keep[at] = true;
        walk(a, at);
        walk(at, b);
      }
    }

    walk(0, pts.length - 1);
    return [
      for (var i = 0; i < pts.length; i++)
        if (keep[i]) pts[i],
    ];
  }

  var tolerance = .003;
  var out = simplify(tolerance);
  while (out.length > titlePathMaxPoints) {
    tolerance *= 1.5;
    out = simplify(tolerance);
  }
  double round(double v) => (v * 10000).round() / 10000;
  return [
    for (final (x, y) in out) ...[round(x), round(y)],
  ];
}
