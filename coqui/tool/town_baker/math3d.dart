import 'dart:math' as math;
import 'dart:typed_data';

class Vec2 {
  const Vec2(this.x, this.y);

  static const zero = Vec2(0, 0);

  final double x;
  final double y;

  Vec2 operator +(Vec2 o) => Vec2(x + o.x, y + o.y);
  Vec2 operator -(Vec2 o) => Vec2(x - o.x, y - o.y);
  Vec2 operator *(double s) => Vec2(x * s, y * s);

  double dot(Vec2 o) => x * o.x + y * o.y;
  double get lengthSquared => x * x + y * y;
  double get length => math.sqrt(lengthSquared);

  Vec2 normalized() {
    final len = length;
    if (len < 1e-12) return zero;
    return Vec2(x / len, y / len);
  }
}

class Vec3 {
  const Vec3(this.x, this.y, this.z);

  static const zero = Vec3(0, 0, 0);
  static const unitX = Vec3(1, 0, 0);
  static const unitY = Vec3(0, 1, 0);
  static const unitZ = Vec3(0, 0, 1);

  final double x;
  final double y;
  final double z;

  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);
  Vec3 operator /(double s) => Vec3(x / s, y / s, z / s);
  Vec3 operator -() => Vec3(-x, -y, -z);

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) =>
      Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);

  double get lengthSquared => x * x + y * y + z * z;
  double get length => math.sqrt(lengthSquared);

  double distanceTo(Vec3 o) => (this - o).length;

  Vec3 normalized() {
    final len = length;
    if (len < 1e-12) return zero;
    return Vec3(x / len, y / len, z / len);
  }

  static Vec3 lerp(Vec3 a, Vec3 b, double t) =>
      Vec3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);

  static Vec3 min(Vec3 a, Vec3 b) =>
      Vec3(math.min(a.x, b.x), math.min(a.y, b.y), math.min(a.z, b.z));

  static Vec3 max(Vec3 a, Vec3 b) =>
      Vec3(math.max(a.x, b.x), math.max(a.y, b.y), math.max(a.z, b.z));
}

class Vec4 {
  const Vec4(this.x, this.y, this.z, this.w);

  static const zero = Vec4(0, 0, 0, 0);

  final double x;
  final double y;
  final double z;
  final double w;

  Vec4 operator +(Vec4 o) => Vec4(x + o.x, y + o.y, z + o.z, w + o.w);
  Vec4 operator -(Vec4 o) => Vec4(x - o.x, y - o.y, z - o.z, w - o.w);
  Vec4 operator *(double s) => Vec4(x * s, y * s, z * s, w * s);

  double dot(Vec4 o) => x * o.x + y * o.y + z * o.z + w * o.w;
  Vec3 toVec3() => Vec3(x, y, z);
}

class Quat {
  const Quat(this.x, this.y, this.z, this.w);

  static const identity = Quat(0, 0, 0, 1);

  final double x;
  final double y;
  final double z;
  final double w;

  factory Quat.fromAxisAngle(Vec3 axis, double radians) {
    final n = axis.normalized();
    final half = radians * 0.5;
    final s = math.sin(half);
    return Quat(n.x * s, n.y * s, n.z * s, math.cos(half));
  }

  Quat operator *(Quat b) => Quat(
    w * b.x + x * b.w + y * b.z - z * b.y,
    w * b.y - x * b.z + y * b.w + z * b.x,
    w * b.z + x * b.y - y * b.x + z * b.w,
    w * b.w - x * b.x - y * b.y - z * b.z,
  );

  Quat multiply(Quat other) => this * other;

  Quat conjugate() => Quat(-x, -y, -z, w);

  Quat inverse() {
    final n2 = x * x + y * y + z * z + w * w;
    if (n2 < 1e-12) return identity;
    return Quat(-x / n2, -y / n2, -z / n2, w / n2);
  }

  Quat normalized() {
    final len = math.sqrt(x * x + y * y + z * z + w * w);
    if (len < 1e-12) return identity;
    return Quat(x / len, y / len, z / len, w / len);
  }

  static Quat nlerp(Quat a, Quat b, double t) {
    var bx = b.x;
    var by = b.y;
    var bz = b.z;
    var bw = b.w;
    final dot = a.x * bx + a.y * by + a.z * bz + a.w * bw;
    if (dot < 0) {
      bx = -bx;
      by = -by;
      bz = -bz;
      bw = -bw;
    }
    return Quat(
      a.x + (bx - a.x) * t,
      a.y + (by - a.y) * t,
      a.z + (bz - a.z) * t,
      a.w + (bw - a.w) * t,
    ).normalized();
  }

  static Quat slerp(Quat a, Quat b, double t) {
    var bx = b.x;
    var by = b.y;
    var bz = b.z;
    var bw = b.w;
    var dot = a.x * bx + a.y * by + a.z * bz + a.w * bw;
    if (dot < 0) {
      dot = -dot;
      bx = -bx;
      by = -by;
      bz = -bz;
      bw = -bw;
    }
    if (dot > 0.9995) {
      return Quat(
        a.x + (bx - a.x) * t,
        a.y + (by - a.y) * t,
        a.z + (bz - a.z) * t,
        a.w + (bw - a.w) * t,
      ).normalized();
    }
    final theta0 = math.acos(dot.clamp(-1.0, 1.0));
    final theta = theta0 * t;
    final sinTheta = math.sin(theta);
    final sinTheta0 = math.sin(theta0);
    final s0 = math.cos(theta) - dot * sinTheta / sinTheta0;
    final s1 = sinTheta / sinTheta0;
    return Quat(
      a.x * s0 + bx * s1,
      a.y * s0 + by * s1,
      a.z * s0 + bz * s1,
      a.w * s0 + bw * s1,
    ).normalized();
  }

  Vec3 rotateVec3(Vec3 v) {
    final qv = Vec3(x, y, z);
    final t = qv.cross(v) * 2.0;
    return v + t * w + qv.cross(t);
  }

  Mat4 toMat4() => Mat4.fromTrs(Vec3.zero, this, const Vec3(1, 1, 1));
}

/// Column-major 4x4 matrix matching glTF 2.0 conventions.
class Mat4 {
  Mat4(this.m);

  final Float64List m;

  factory Mat4.identity() {
    final out = Float64List(16);
    out[0] = 1;
    out[5] = 1;
    out[10] = 1;
    out[15] = 1;
    return Mat4(out);
  }

  factory Mat4.fromList(List<double> values) {
    final out = Float64List(16);
    for (var i = 0; i < 16; i++) {
      out[i] = values[i];
    }
    return Mat4(out);
  }

  factory Mat4.fromTrs(Vec3 t, Quat r, Vec3 s) {
    final q = r.normalized();
    final x = q.x;
    final y = q.y;
    final z = q.z;
    final w = q.w;

    final x2 = x + x;
    final y2 = y + y;
    final z2 = z + z;
    final xx = x * x2;
    final xy = x * y2;
    final xz = x * z2;
    final yy = y * y2;
    final yz = y * z2;
    final zz = z * z2;
    final wx = w * x2;
    final wy = w * y2;
    final wz = w * z2;

    final out = Float64List(16);
    out[0] = (1 - (yy + zz)) * s.x;
    out[1] = (xy + wz) * s.x;
    out[2] = (xz - wy) * s.x;
    out[3] = 0;

    out[4] = (xy - wz) * s.y;
    out[5] = (1 - (xx + zz)) * s.y;
    out[6] = (yz + wx) * s.y;
    out[7] = 0;

    out[8] = (xz + wy) * s.z;
    out[9] = (yz - wx) * s.z;
    out[10] = (1 - (xx + yy)) * s.z;
    out[11] = 0;

    out[12] = t.x;
    out[13] = t.y;
    out[14] = t.z;
    out[15] = 1;
    return Mat4(out);
  }

  Mat4 operator *(Mat4 b) => multiply(b);

  Mat4 multiply(Mat4 b) {
    final a = m;
    final bm = b.m;
    final out = Float64List(16);
    for (var col = 0; col < 4; col++) {
      final b0 = bm[col * 4];
      final b1 = bm[col * 4 + 1];
      final b2 = bm[col * 4 + 2];
      final b3 = bm[col * 4 + 3];
      out[col * 4] = a[0] * b0 + a[4] * b1 + a[8] * b2 + a[12] * b3;
      out[col * 4 + 1] = a[1] * b0 + a[5] * b1 + a[9] * b2 + a[13] * b3;
      out[col * 4 + 2] = a[2] * b0 + a[6] * b1 + a[10] * b2 + a[14] * b3;
      out[col * 4 + 3] = a[3] * b0 + a[7] * b1 + a[11] * b2 + a[15] * b3;
    }
    return Mat4(out);
  }

  Vec3 transformPoint(Vec3 p) {
    final x = m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12];
    final y = m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13];
    final z = m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14];
    final w = m[3] * p.x + m[7] * p.y + m[11] * p.z + m[15];
    if (w != 0 && w != 1) {
      return Vec3(x / w, y / w, z / w);
    }
    return Vec3(x, y, z);
  }

  Vec3 transformDirection(Vec3 d) => Vec3(
    m[0] * d.x + m[4] * d.y + m[8] * d.z,
    m[1] * d.x + m[5] * d.y + m[9] * d.z,
    m[2] * d.x + m[6] * d.y + m[10] * d.z,
  );

  Vec3 extractScale() {
    final sx = math.sqrt(m[0] * m[0] + m[1] * m[1] + m[2] * m[2]);
    final sy = math.sqrt(m[4] * m[4] + m[5] * m[5] + m[6] * m[6]);
    final sz = math.sqrt(m[8] * m[8] + m[9] * m[9] + m[10] * m[10]);
    return Vec3(sx, sy, sz);
  }

  Quat extractRotation() {
    final s = extractScale();
    final sx = s.x > 1e-12 ? s.x : 1.0;
    final sy = s.y > 1e-12 ? s.y : 1.0;
    final sz = s.z > 1e-12 ? s.z : 1.0;

    final m00 = m[0] / sx;
    final m10 = m[1] / sx;
    final m20 = m[2] / sx;
    final m01 = m[4] / sy;
    final m11 = m[5] / sy;
    final m21 = m[6] / sy;
    final m02 = m[8] / sz;
    final m12 = m[9] / sz;
    final m22 = m[10] / sz;

    final trace = m00 + m11 + m22;
    if (trace > 0) {
      final k = math.sqrt(trace + 1.0) * 2.0;
      return Quat(
        (m21 - m12) / k,
        (m02 - m20) / k,
        (m10 - m01) / k,
        0.25 * k,
      ).normalized();
    } else if (m00 > m11 && m00 > m22) {
      final k = math.sqrt(1.0 + m00 - m11 - m22) * 2.0;
      return Quat(
        0.25 * k,
        (m01 + m10) / k,
        (m02 + m20) / k,
        (m21 - m12) / k,
      ).normalized();
    } else if (m11 > m22) {
      final k = math.sqrt(1.0 + m11 - m00 - m22) * 2.0;
      return Quat(
        (m01 + m10) / k,
        0.25 * k,
        (m12 + m21) / k,
        (m02 - m20) / k,
      ).normalized();
    } else {
      final k = math.sqrt(1.0 + m22 - m00 - m11) * 2.0;
      return Quat(
        (m02 + m20) / k,
        (m12 + m21) / k,
        0.25 * k,
        (m10 - m01) / k,
      ).normalized();
    }
  }

  Mat4 transpose() {
    final out = Float64List(16);
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        out[c * 4 + r] = m[r * 4 + c];
      }
    }
    return Mat4(out);
  }

  Mat4 invert() {
    final a00 = m[0], a01 = m[1], a02 = m[2], a03 = m[3];
    final a10 = m[4], a11 = m[5], a12 = m[6], a13 = m[7];
    final a20 = m[8], a21 = m[9], a22 = m[10], a23 = m[11];
    final a30 = m[12], a31 = m[13], a32 = m[14], a33 = m[15];

    final b00 = a00 * a11 - a01 * a10;
    final b01 = a00 * a12 - a02 * a10;
    final b02 = a00 * a13 - a03 * a10;
    final b03 = a01 * a12 - a02 * a11;
    final b04 = a01 * a13 - a03 * a11;
    final b05 = a02 * a13 - a03 * a12;
    final b06 = a20 * a31 - a21 * a30;
    final b07 = a20 * a32 - a22 * a30;
    final b08 = a20 * a33 - a23 * a30;
    final b09 = a21 * a32 - a22 * a31;
    final b10 = a21 * a33 - a23 * a31;
    final b11 = a22 * a33 - a23 * a32;

    final det =
        b00 * b11 - b01 * b10 + b02 * b09 + b03 * b08 - b04 * b07 + b05 * b06;
    if (det.abs() < 1e-18) return Mat4.identity();
    final invDet = 1.0 / det;

    final out = Float64List(16);
    out[0] = (a11 * b11 - a12 * b10 + a13 * b09) * invDet;
    out[1] = (a02 * b10 - a01 * b11 - a03 * b09) * invDet;
    out[2] = (a31 * b05 - a32 * b04 + a33 * b03) * invDet;
    out[3] = (a22 * b04 - a21 * b05 - a23 * b03) * invDet;
    out[4] = (a12 * b08 - a10 * b11 - a13 * b07) * invDet;
    out[5] = (a00 * b11 - a02 * b08 + a03 * b07) * invDet;
    out[6] = (a32 * b02 - a30 * b05 - a33 * b01) * invDet;
    out[7] = (a20 * b05 - a22 * b02 + a23 * b01) * invDet;
    out[8] = (a10 * b10 - a11 * b08 + a13 * b06) * invDet;
    out[9] = (a01 * b08 - a00 * b10 - a03 * b06) * invDet;
    out[10] = (a30 * b04 - a31 * b02 + a33 * b00) * invDet;
    out[11] = (a21 * b02 - a20 * b04 - a23 * b00) * invDet;
    out[12] = (a11 * b07 - a10 * b09 - a12 * b06) * invDet;
    out[13] = (a00 * b09 - a01 * b07 + a02 * b06) * invDet;
    out[14] = (a31 * b01 - a30 * b03 - a32 * b00) * invDet;
    out[15] = (a20 * b03 - a21 * b01 + a22 * b00) * invDet;
    return Mat4(out);
  }

  Mat4 invertAffine() => invert();
}
