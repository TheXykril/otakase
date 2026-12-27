// What the fireflies draw over a picture that has stood still: Otakase's own
// things, as lines in a box of 1280 x 720.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'liquid_gold.dart';

/// The [round]th drawing of a pause: the shop and one of the dishes in turn.
/// Rarely, by the pause's own [luck], it is the app's seal instead.
GoldDrawing goldThing(int round, int luck) {
  if (round > 0 && math.Random(luck + round).nextInt(20) == 0) return goldSeal;
  return round.isEven ? _shop : _dishes[(luck + round ~/ 2) % 3];
}

/// Reads the letters M, L, Q, C and Z of a drawn path, and A for a part of an
/// ellipse: middle, radii, and the degrees from where and how far.
Path _path(String text) {
  final bits = RegExp(r'[A-Z]|-?[\d.]+').allMatches(text).map((m) => m[0]!);
  final rest = bits.toList().reversed.toList();
  final path = Path();
  double next() => double.parse(rest.removeLast());
  var letter = 'M';
  while (rest.isNotEmpty) {
    if (double.tryParse(rest.last) == null) letter = rest.removeLast();
    switch (letter) {
      case 'M':
        path.moveTo(next(), next());
      case 'L':
        path.lineTo(next(), next());
      case 'Q':
        path.quadraticBezierTo(next(), next(), next(), next());
      case 'C':
        path.cubicTo(next(), next(), next(), next(), next(), next());
      case 'A':
        final middle = Offset(next(), next());
        path.addArc(
          Rect.fromCenter(
            center: middle,
            width: next() * 2,
            height: next() * 2,
          ),
          next() * math.pi / 180,
          next() * math.pi / 180,
        );
      default:
        path.close();
    }
  }
  return path;
}

GoldLine _ink(
  String path, {
  List<double> widths = const [7],
  double? at,
  bool drips = true,
}) => GoldLine(_path(path), widths: widths, at: at, drips: drips);

// Brush strokes in a box of 1000, with how wide the brush is along each.
const _even = <double>[69, 89, 79, 79, 82, 72],
    _thin = <double>[96, 93, 79, 58, 34, 14],
    _flat = <double>[58, 51, 48, 50, 58, 79, 51];
const _signs = <String, List<(String, List<double>)>>{
  '任': [
    ('M330 90 C300 210 210 370 80 490', _thin),
    ('M238 345 C243 480 243 700 238 905', _even),
    ('M850 135 C740 195 590 235 415 255', _thin),
    ('M365 520 C550 500 780 492 955 500', _flat),
    ('M652 225 C656 400 656 620 652 835', _even),
    ('M425 850 C560 836 760 832 915 842', _flat),
  ],
  '休': [
    ('M320 90 C290 220 200 380 80 495', _thin),
    ('M232 345 C237 500 237 720 232 912', _even),
    ('M375 345 C560 325 780 318 945 325', _flat),
    ('M655 100 C660 350 660 640 655 922', _even),
    ('M640 345 C600 490 500 650 365 750', _thin),
    ('M672 345 C725 480 825 625 965 725', [45, 58, 75, 93, 103, 51]),
  ],
  'お': [
    ('M180 345 C320 342 450 318 560 285', _flat),
    (
      'M375 120 C384 330 380 560 374 750 C368 850 300 872 238 822 C176 768 230 690 345 622 C480 540 640 490 745 566 C850 650 800 805 600 862',
      [79, 79, 75, 72, 62, 55, 58, 65, 75, 82, 69, 27],
    ),
    ('M700 200 C775 235 835 285 880 350', [45, 75, 93, 69]),
  ],
  'せ': [
    ('M95 440 C350 412 650 362 915 332', _flat),
    (
      'M680 140 C692 300 692 450 676 565 C666 622 622 612 565 556',
      [75, 86, 82, 75, 62, 24],
    ),
    (
      'M325 205 C332 400 322 600 342 735 C360 850 480 872 815 842',
      [75, 82, 79, 75, 72, 72, 75, 82, 62],
    ),
  ],
};

/// [sign] written with a brush in a box of [size] at [at], from second [from]
/// on, a stroke every [pace] seconds.
List<GoldLine> _sign(
  String sign,
  Offset at,
  double size,
  double from, {
  double pace = .42,
  double fat = 1,
}) => [
  for (final (i, (path, widths)) in _signs[sign]!.indexed)
    GoldLine(
      _path(path).transform(
        (Matrix4.diagonal3Values(
          size / 1000,
          size / 1000,
          1,
        )..setTranslationRaw(at.dx, at.dy, 0)).storage,
      ),
      widths: [for (final width in widths) width * fat * size / 1000],
      at: from + i * pace,
      brushed: true,
    ),
];

/// The app's logo as a seal, its 任 written stroke by stroke.
final goldSeal = GoldDrawing([
  _ink(
    'M470 150 L810 150 Q850 150 850 190 L850 530 Q850 570 810 570 L470 570 Q430 570 430 530 L430 190 Q430 150 470 150',
    widths: const [10.8],
    at: 1.3,
  ),
  _ink(
    'M479 170 L801 170 Q830 170 830 199 L830 521 Q830 550 801 550 L479 550 Q450 550 450 521 L450 199 Q450 170 479 170',
    widths: const [4],
    at: 1.6,
    drips: false,
  ),
  ..._sign('任', const Offset(480, 198), 320, 2.1),
]);

/// What the cook serves.
final _dishes = [
  GoldDrawing([
    // The board it is served on.
    _ink('M330 470 L950 470 L968 500 L312 500 Z', widths: const [7.9]),
    _ink('M400 500 L400 536 L452 536 L452 500', widths: const [7.2]),
    _ink('M828 500 L828 536 L880 536 L880 500', widths: const [7.2]),
    // Salmon on rice.
    _ink(
      'M366 398 C372 340 440 306 512 310 C588 314 640 346 646 396 C648 420 630 428 612 418 C560 394 456 392 402 416 C380 426 362 420 366 398 Z',
      widths: const [8.6],
    ),
    _ink('M424 332 C440 352 444 372 434 400', widths: const [4.3, 5.8, 3.6]),
    _ink('M474 313 C492 336 496 364 488 392', widths: const [4.3, 5.8, 3.6]),
    _ink('M526 311 C546 336 550 364 544 394', widths: const [4.3, 5.8, 3.6]),
    _ink('M580 326 C598 348 602 376 596 408', widths: const [4.3, 5.8, 3.6]),
    _ink('M390 422 C382 444 386 462 398 470', widths: const [7.2]),
    _ink('M628 424 C636 444 632 462 620 470', widths: const [7.2]),
    _ink('M436 432 Q444 426 452 434', widths: const [4.3], drips: false),
    _ink('M486 446 Q494 438 504 446', widths: const [4.3], drips: false),
    _ink('M540 430 Q550 424 558 432', widths: const [4.3], drips: false),
    _ink('M580 450 Q588 444 596 452', widths: const [4.3], drips: false),
    // Egg with a belt of nori.
    _ink(
      'M690 352 Q692 334 712 334 L890 334 Q910 334 912 352 L916 396 Q916 410 900 410 L704 410 Q688 410 688 396 Z',
      widths: const [8.6],
    ),
    _ink('M702 410 C694 440 698 460 710 470', widths: const [7.2]),
    _ink('M902 410 C910 440 906 460 894 470', widths: const [7.2]),
    _ink('M778 334 L774 470', widths: const [9.4]),
    _ink('M826 334 L830 470', widths: const [9.4]),
    _ink(
      'M716 352 C734 346 750 346 762 348',
      widths: const [3.6],
      drips: false,
    ),
    _ink('M730 438 Q738 430 748 438', widths: const [4.3], drips: false),
    _ink('M856 440 Q866 432 874 440', widths: const [4.3], drips: false),
  ]),
  GoldDrawing([
    _ink('A640 330 170 40 180 360', widths: const [8.6]),
    _ink(
      'M470 332 C472 440 520 520 596 530 L684 530 C760 520 808 440 810 332',
      widths: const [10.1],
    ),
    _ink('M590 531 L596 556 L684 556 L690 531', widths: const [7.9]),
    _ink('M500 340 C560 362 720 362 780 340', widths: const [5]),
    _ink(
      'M473 372 C498 424 520 384 546 408 C566 440 590 396 616 420 C646 456 672 392 700 416 C728 442 760 402 807 372',
      widths: const [6.5],
    ),
    _ink(
      'M590 280 C552 244 622 214 588 172 C566 144 590 120 602 104',
      widths: const [2.9, 6.5, 7.9, 5.8, 2.2],
      drips: false,
    ),
    _ink(
      'M652 270 C690 230 616 198 654 150 C678 122 656 96 642 82',
      widths: const [2.9, 6.5, 7.9, 5.8, 2.2],
      drips: false,
    ),
    _ink(
      'M712 282 C680 250 742 222 712 184 C696 160 712 144 722 132',
      widths: const [2.2, 5.8, 6.5, 4.3, 2.2],
      drips: false,
    ),
  ]),
  GoldDrawing([
    _ink('A514 278 72 70 -60 360', widths: const [10.1]),
    _ink('A624 364 72 70 -60 360', widths: const [10.1]),
    _ink('A734 450 72 70 -60 360', widths: const [10.1]),
    _ink('M792 496 L934 606', widths: const [9.4]),
    _ink('M454 232 L418 204', widths: const [9.4]),
    _ink(
      'M476 262 C480 242 494 230 512 226',
      widths: const [2.9, 6.5, 2.9],
      drips: false,
    ),
    _ink(
      'M586 348 C590 328 604 316 622 312',
      widths: const [2.9, 6.5, 2.9],
      drips: false,
    ),
    _ink(
      'M696 434 C700 414 714 402 732 398',
      widths: const [2.9, 6.5, 2.9],
      drips: false,
    ),
    // Sauce.
    _ink(
      'M446 290 C470 318 486 292 506 310 C526 332 548 300 582 296',
      widths: const [5.8],
    ),
    _ink(
      'M556 376 C580 404 596 378 616 396 C636 418 658 386 692 382',
      widths: const [5.8],
    ),
    _ink(
      'M666 462 C690 490 706 464 726 482 C746 504 768 472 802 468',
      widths: const [5.8],
    ),
  ]),
];

/// The shop on a break: its curtain, and a lantern that says it rests.
final _shop = GoldDrawing(
  [
    _ink('M262 150 L1010 150', widths: const [12.2], at: 1.3),
    _ink('M262 138 L262 162', widths: const [10.1], at: 1.4),
    _ink('M1010 138 L1010 162', widths: const [10.1], at: 1.9),
    for (final (i, x) in [300.0, 532.0, 764.0].indexed) ...[
      _ink(
        'M$x 156 L$x 500 Q${x + 54} 516 ${x + 104} 502 Q${x + 156} 488 ${x + 208} 504 L${x + 208} 156',
        widths: const [7.2],
        at: 1.7 + i * .25,
      ),
      _ink(
        'M${x + 14} 482 Q${x + 60} 494 ${x + 104} 482 Q${x + 152} 470 ${x + 194} 484',
        widths: const [3.2],
        at: 2.6 + i * .2,
        drips: false,
      ),
      ..._sign(
        ['お', '任', 'せ'][i],
        Offset(x + 24, 230),
        160,
        2.5 + i * .75,
        pace: .24,
        fat: 1.15,
      ),
    ],
    // Lantern.
    _ink('M1120 96 L1120 196', widths: const [5], at: 2.0, drips: false),
    _ink(
      'M1084 200 L1156 200 L1156 216 L1084 216 Z',
      widths: const [7.2],
      at: 2.2,
    ),
    _ink('M1088 217 C1030 250 1030 420 1088 452', widths: const [8.6], at: 2.5),
    _ink('M1152 217 C1210 250 1210 420 1152 452', widths: const [8.6], at: 2.5),
    _ink(
      'M1084 453 L1156 453 L1156 469 L1084 469 Z',
      widths: const [7.2],
      at: 3.0,
    ),
    for (final (i, y) in [252.0, 290.0, 378.0, 416.0].indexed)
      _ink(
        'M${[1056, 1047, 1047, 1056][i]} $y Q1120 ${y + 9} ${[1184, 1193, 1193, 1184][i]} $y',
        widths: const [3.2],
        at: 2.9 + i * .1,
        drips: false,
      ),
    _ink('M1112 470 L1112 520', widths: const [4.3], at: 3.2, drips: false),
    _ink('M1120 470 L1120 534', widths: const [4.3], at: 3.25, drips: false),
    _ink('M1128 470 L1128 522', widths: const [4.3], at: 3.3, drips: false),
    ..._sign('休', const Offset(1070, 283), 100, 3.4, pace: .16, fat: 1.2),
  ],
  sway: (place, seconds) {
    if (place.dx > 1030) {
      return Offset(7 * math.sin(seconds * .9 + 1) * (place.dy - 96) / 380, 0);
    }
    final low = math.max(0, place.dy - 150) / 350;
    return Offset(
      9 * low * math.sin(seconds * 1.15 + place.dx * .006),
      6 * low * math.sin(seconds * 1.5 + place.dx * .018),
    );
  },
);
