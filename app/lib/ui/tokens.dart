// Design tokens: the only place colours, corner radii, spacing and motion
// values are written down. Screens and components refer to these names.
import 'package:flutter/animation.dart';

// Colour.
const bg = Color(0xff0e0d0c),
    bgDeep = Color(0xff080707),
    panel = Color(0xff191614),
    line = Color(0xff3c332d),
    fg = Color(0xffece4d6),
    fgBright = Color(0xfffff8ec),
    muted = Color(0xffb9b0a4),
    panelRaised = Color(0xff211b18),
    selectedPanel = Color(0xff2b221e),
    lineStrong = Color(0xff655046),
    accentText = Color(0xfff28b74),
    disabled = Color(0xff8a8276),
    shu = Color(0xffd2492f),
    accentDeep = Color(0xffa83a22),
    ok = Color(0xff9bb67a),
    warn = Color(0xffe3b45a);

/// Destructive actions and errors. Cautions keep [warn].
const danger = KageColors.danger;

/// Divider between rows, quieter than [line].
const hairline = Color(0xff2a2420);

/// Soft drop shadow under floating plates.
const scrim = Color(0x99000000);

/// Seek bars: the part not played yet, the part already buffered, and
/// the striped band under a skip span.
const trackRest = Color(0xff5a5148),
    trackBuffered = Color(0xffa09282),
    skipBand = Color(0xff302923);

/// Edge of the phone resume card.
const resumeEdge = Color(0xff4a342a);

/// The seal mark's shaded side.
const sealShade = Color(0xff582419);

/// The paper strip that seals a locked profile: nearly black, with an edge
/// that sets it off the book, and pale fibres along a tear.
const sealPaper = Color(0xff17110e),
    sealEdge = Color(0xff4a3a30),
    sealFibre = Color(0xffcdbb98);

/// The gold that mends its tears and the fire that burns it: the metal, its
/// shine, the glow around it, and scorched paper.
const sealGold = Color(0xffd9971f),
    sealGlint = Color(0xfffff0b8),
    sealEmber = Color(0xffff7a24),
    sealChar = Color(0xff2b160b);

/// Gold that is not lit: what the evening has still to serve.
const goldRest = Color(0xff6b4c1a);

/// A bento: the box, its red lacquer inside, a compartment that was emptied,
/// and the gold around the one being eaten.
const bentoBox = Color(0xff070606),
    bentoRed = Color(0xff8d2b1c),
    bentoEaten = Color(0xff2a0f0a),
    bentoGold = Color(0xfff6cf74);

/// The light on a fold of the shop curtain.
const curtainFold = Color(0xff2b201b);

/// The second subtitles, told apart from the first ones by their colour.
const subtitleGold = Color(0xfff6cf74);

/// The ruler's gates: the hall they stand in, their wood, iron and brass, the
/// gold of the kanji on them, and the light behind their doors from the
/// middle out.
const gateHall = Color(0xff24160c),
    gateDeep = Color(0xff120c09),
    gateDark = Color(0xff060403),
    gateWood = Color(0xff241b16),
    gateGrain = Color(0xff3a2d25),
    gateIron = Color(0xff43352b),
    gateBrass = Color(0xff8a5f22),
    gateGold = Color(0xffb07a28),
    gateGlare = Color(0xffffe8a8),
    gateLight = Color(0xffffba54),
    gateEmber = Color(0xffbe5a0a),
    gateFire = Color(0xffff8c28);

/// The night market. Its ground from the top down and the light on it, its
/// lanterns from the middle out, and what the stalls, the masks and the pond
/// are made of.
abstract final class MarketColors {
  static const sky = [Color(0xff170b07), Color(0xff2a110a), Color(0xff0b0706)],
      glow = Color(0xff4a1c0e),
      words = Color(0xffded0bd),
      rope = Color(0xff3a261c),
      lantern = [Color(0xffff9a4e), Color(0xffd2492f), Color(0xff7c2114)],
      lanternLight = Color(0xffff6a2c),
      lanternRib = Color(0xff5a150b),
      lacquer = Color(0xff120c0a),
      ink = Color(0xff1a0d09),
      awning = [Color(0xffb83a22), Color(0xffe9d9bd)],
      stallLight = Color(0xff7a3413),
      stallDark = Color(0xff1d0f0a),
      wood = Color(0xff1b1310),
      woodGrain = Color(0xff2c211c),
      paper = Color(0xffefe2c6),
      paperInk = Color(0xffb83a22),
      mask = Color(0xfff4e8d2),
      maskRed = Color(0xffd2492f),
      maskDeep = Color(0xffa3301c),
      maskGold = Color(0xffe8a730),
      water = [Color(0xff1f2f30), Color(0xff0f1718), Color(0xff070a0a)],
      ripple = Color(0xffff9650),
      fins = [Color(0xffd2492f), Color(0xffe8a730), Color(0xffe59aa5)],
      gauze = Color(0xfffff6e4),
      handle = Color(0xffe9dcc4),
      cork = Color(0xffc79a62),
      sight = Color(0xffffd98a),
      spark = Color(0xffffb84a);

  /// Each firework's three rings of light from the outside in, and its heads.
  static const fires = [
        [Color(0xffffe3a0), Color(0xfff0b040), Color(0xffff7a3c)],
        [Color(0xffffb08a), Color(0xffe8553a), Color(0xffffd98a)],
        [Color(0xfffff3cf), Color(0xffffd98a), Color(0xffe8a730)],
        [Color(0xffffc9d2), Color(0xffe59aa5), Color(0xffff7a3c)],
      ],
      fireHead = Color(0xfffffbe8),
      fireSky = Color(0xff060505);
}

/// The bamboo people's wishes hang from.
const bamboo = Color(0xff2f5527), bambooLeaf = Color(0xff44793a);

/// The night over the ruler's world from high up to the horizon, and what
/// shines in it.
const nightHigh = Color(0xff07080d),
    nightDeep = Color(0xff12151f),
    nightLow = Color(0xff241c2a),
    moonFace = Color(0xfff8efd8),
    moonSea = Color(0xff785028),
    moonLight = Color(0xff9fc4f0),
    sunFace = Color(0xffff9a4a);

/// The tiles that cover the app while the ruler changes it: their red from
/// the middle to the rim, darkest and lightest, and what is cut into them.
const tileHeart = [Color(0xff78100c), Color(0xffa0100c)],
    tileRim = [Color(0xff420606), Color(0xff580606)],
    tileGround = Color(0xff280202),
    tileSeam = Color(0xffff5a3c),
    tileInk = Color(0xffffb09a);

/// The looks the ruler gives the whole app for some days. In each one the
/// sky from the top down, what stands in for [shu], [accentText] and
/// [accentDeep], and what the things in it are made of.
abstract final class WinterColors {
  static const sky = [Color(0xff060d18), Color(0xff10263c), Color(0xff0a1626)],
      accent = Color(0xff79c4ee),
      accentText = Color(0xff9ed6f5),
      accentDeep = Color(0xff2f6f94),
      star = Color(0xffe6f2ff),
      farRidge = Color(0xff17324b),
      ridgeSnow = Color(0xff3a5a76),
      nearRidge = Color(0xff0c1d2e),
      snow = [
        Color(0xffffffff),
        Color(0xffe9f1f8),
        Color(0xffb9cde0),
        Color(0xff8fabc6),
      ],
      ice = [Color(0xd8e4f3ff), Color(0xaa9fd0f0)],
      flake = Color(0xfff3f8fc);
}

abstract final class NewYearColors {
  static const sky = [Color(0xff140a14), Color(0xff3a120e), Color(0xff1c0c0a)],
      accent = Color(0xffef5a34),
      accentText = Color(0xffff9a78),
      accentDeep = Color(0xffa83016),
      sun = [Color(0xffff6a3a), Color(0xffe23a22), Color(0xffa81d14)],
      sunGlow = Color(0xffff5a28),
      ray = [Color(0x4de88c28), Color(0x1fc8461e), Color(0x00a02814)],
      ropeCore = Color(0xff8a6a34),
      rope = [
        Color(0xff5a4119),
        Color(0xffb8924c),
        Color(0xffe3c27a),
        Color(0xffa37f3e),
      ],
      paper = Color(0xfffbf6ec),
      paperShade = Color(0xffded5c6),
      goldLeaf = [Color(0xfff6cf6a), Color(0xffd9971f), Color(0xfffff0b8)],
      sparks = [Color(0xffffe9b0), Color(0xffff9a5a), Color(0xffbfe8a0)];
}

abstract final class ChristmasColors {
  static const sky = [Color(0xff06140d), Color(0xff0c2417), Color(0xff081a11)],
      accent = Color(0xffe5533c),
      accentText = Color(0xffff9484),
      accentDeep = Color(0xff9c2c1c),
      star = Color(0xffffe9b8),
      hearth = Color(0xffff963c),
      fir = [
        [Color(0xff0d2a1a), Color(0xff123622)],
        [Color(0xff1c4a2e), Color(0xff17402a)],
        [Color(0xff3a7a4c), Color(0xff2c6640)],
      ],
      bulb = Color(0xfffff3cf),
      bulbLight = Color(0xffffb050),
      hook = Color(0xffd9a441),
      baubles = [
        [Color(0xffff9a7a), Color(0xffd2412c), Color(0xff6a1408)],
        [Color(0xffffe9a8), Color(0xffe0a430), Color(0xff7a4a08)],
        [Color(0xff8fd0a4), Color(0xff2f7a4e), Color(0xff0c2f1c)],
      ],
      ink = Color(0xffffe9c4);
}

abstract final class SpringColors {
  static const sky = [Color(0xff1a0c16), Color(0xff331628), Color(0xff1d0e19)],
      accent = Color(0xfff58aa8),
      accentText = Color(0xfff9a9bf),
      accentDeep = Color(0xff9c3d5a),
      moon = Color(0xfff7dfe0),
      moonGlow = Color(0xfff0a0b8),
      wood = Color(0xff3a221b),
      blossom = [Color(0xffd9668a), Color(0xfff7a8bf), Color(0xffffd9e4)],
      pollen = Color(0xffffe9a8),
      petals = [Color(0xfff9b9cb), Color(0xffffd9e4), Color(0xffe98aa8)];
}

abstract final class SummerColors {
  static const sky = [Color(0xff04121c), Color(0xff08303f), Color(0xff05202b)],
      accent = Color(0xff35c0cc),
      accentText = Color(0xff6fd8e0),
      accentDeep = Color(0xff14707a),
      star = Color(0xffddffff),
      moon = Color(0xffeaf6ee),
      moonGlow = Color(0xff7fd0d8),
      wave = [Color(0xff06222e), Color(0xff0a3341)],
      foam = Color(0xff2f7580),
      firefly = Color(0xffd2ff82),
      fireflyHeart = Color(0xfffaffdc),
      string = Color(0xaad8e6e8),
      glass = [Color(0x66d8f6f8), Color(0x445fb8c8), Color(0x88bdeef2)],
      glassEdge = Color(0xccd5f3f6),
      fish = Color(0xffe4482f),
      glassWater = Color(0xaa2f9fb4),
      note = Color(0xfff2ead8);
}

abstract final class AutumnColors {
  static const sky = [Color(0xff150a05), Color(0xff38180a), Color(0xff1c0d06)],
      accent = Color(0xfff2913d),
      accentText = Color(0xfff8ad6b),
      accentDeep = Color(0xff9a4d12),
      moon = Color(0xffffd58a),
      moonGlow = Color(0xfff08a30),
      wood = Color(0xff3a2012),
      leaves = [
        [Color(0xff7c1408), Color(0xffd93a1c)],
        [Color(0xffa8330c), Color(0xfff07a22)],
        [Color(0xffc05a10), Color(0xfff6b13a)],
        [Color(0xff560a08), Color(0xffb3261a)],
      ];
}

abstract final class HalloweenColors {
  static const sky = [Color(0xff0b0614), Color(0xff2a1246), Color(0xff150a26)],
      accent = Color(0xffff8a2a),
      accentText = Color(0xffffa65c),
      accentDeep = Color(0xff9c4a08),
      moon = Color(0xfff3c98a),
      moonGlow = Color(0xffc86ad0),
      bat = Color(0xff08040e),
      thread = Color(0xa0d9d2e8),
      pumpkin = [Color(0xffff9a35), Color(0xffe2691a), Color(0xff7c2c08)],
      rib = Color(0x555a1e06),
      stalk = Color(0xff2c4a22),
      candle = Color(0xffffe282),
      candleLight = Color(0xffff821e),
      wisp = [Color(0xfff4f8ff), Color(0xffa9c0ff), Color(0xff6a5af0)];
}

/// The sky outside in dark colours: a deep blue by day, red and violet when
/// the sun is low. It is never light, whatever the hour.
abstract final class SkyColors {
  /// The sky from the top down to the roofs, by the hour of the sky.
  static const hours = [
        (0.0, _night),
        (5.0, [Color(0xff080914), Color(0xff12112a), Color(0xff201830)]),
        (6.2, [Color(0xff0a0d1a), Color(0xff1c1426), Color(0xff46201c)]),
        (8.0, [Color(0xff08111a), Color(0xff0f1f2a), Color(0xff2a2420)]),
        (12.4, [Color(0xff07141d), Color(0xff0a222d), Color(0xff123038)]),
        (16.4, [Color(0xff08111a), Color(0xff121e26), Color(0xff30261a)]),
        (18.3, [Color(0xff0b0a18), Color(0xff201020), Color(0xff5a2014)]),
        (19.8, [Color(0xff080914), Color(0xff140f1e), Color(0xff2c141a)]),
        (21.0, _night),
        (24.0, _night),
      ],
      covered = [Color(0xff090c10), Color(0xff0f151a), Color(0xff182026)],
      /// Below the town.
      ground = Color(
        0xff080b11,
      );
  static const _night = [
    Color(0xff070a12),
    Color(0xff0a1122),
    Color(0xff0f1a2c),
  ];

  static const star = Color(0xffeaf0ff),
      moon = Color(0xfff3ead0),
      moonGlow = Color(0xff6f7a9c),
      sun = Color(0xfff4d9a0),
      sunLow = Color(0xffd2492f),
      sunGlow = Color(0xffffe2a8),
      sunGlowLow = Color(0xffff6a3a),
      sunFoot = Color(0xff5a1008);

  /// Clouds at night and by day, thin and thick, and the dark in them.
  static const cloud = [Color(0xff1c212c), Color(0xff3a4448)],
      thickCloud = [Color(0xff171a1f), Color(0xff2b3236)],
      cloudShade = Color(0xff05070a);

  /// The town: the roofs far and near with the walls below them, their
  /// ridges, and the light along them by day, at night and from a low sun.
  static const farTown = [Color(0xff141b26), Color(0xff161e2a)],
      nearTown = [Color(0xff080b11), Color(0xff0b1018)],
      pagoda = [Color(0xff0b1018), Color(0xff0c121b)],
      tiles = Color(0x10ffffff),
      ridge = Color(0xff05070a),
      edge = Color(0xffcfd8d2),
      edgeNight = Color(0xff8fa8d0),
      edgeLow = Color(0xffff7a4a),
      farWindow = Color(0x88ffb45a),
      windows = [Color(0xffffb250), Color(0xffffc06a), Color(0xffffd08a)],
      windowFrame = Color(0xff3a2208),
      farSnow = Color(0xff36485a),
      nearSnow = Color(0xff4e6378);

  static const rain = Color(0xffdeeaf4),
      farRain = Color(0xffa8bed4),
      splash = Color(0xffe8f2fa),
      drop = [Color(0xff9fb6c8), Color(0xffc9dae6), Color(0xffffffff)],
      flake = Color(0xfff7f3ea),
      farFlake = Color(0xffd5dfe8),
      mist = Color(0xff59636a),
      mistVeil = Color(0xffb0bac0);

  static const bolt = Color(0xffe8a22a),
      boltHeart = Color(0xfffff3c8),
      boltGlow = Color(0xffffb02e),
      boltEdge = Color(0xffffc85a),
      boltLight = Color(0xffffce78);
}

/// The street of lit windows: the night over it, its houses, what a window is
/// made of, and the curtain of the own one from its folds to its light.
abstract final class StreetColors {
  static const sky = [Color(0xff0d0f18), Color(0xff171722)],
      hills = Color(0xff1d1c2a),
      roof = Color(0xff3a2b22),
      wall = Color(0xff201813),
      frame = Color(0xff120d0a),
      dark = Color(0xff2f2722),
      light = Color(0xffe9b04a),
      glow = Color(0xffd9971f),
      plate = Color(0xff2b231f),
      asleep = Color(0xffa79c90),
      rod = Color(0xff4a3a2f),
      curtain = [Color(0xff3a1610), Color(0xff5b2217)],
      picked = Color(0xff211a12);
}

/// The desktop header island, a step darker than [bgDeep].
const islandFill = Color(0xff0b0a09);

/// The sign-in buttons of Discord and Google, in their own colours.
const discordFill = Color(0xff5865f2),
    discordInk = Color(0xffffffff),
    googleFill = Color(0xffffffff),
    googleInk = Color(0xff1f1f1f);

/// The flags beside the languages, in the colours their countries set.
const flagOfLithuania = [
  Color(0xfffdb913),
  Color(0xff006a44),
  Color(0xffc1272d),
];
const flagOfBritain = (
  blue: Color(0xff012169),
  white: Color(0xffffffff),
  red: Color(0xffc8102e),
);

/// The badges of the trackers, and the letters on them.
const aniListFill = Color(0xff1b6fb3),
    malFill = Color(0xff2e51a2),
    traktFill = Color(0xffc5202c),
    trackerInk = Color(0xffffffff);

/// White behind QR codes, which scanners need.
const qrPaper = Color(0xffffffff);

/// Black shades over video and art, by strength.
const shadeClear = Color(0x00000000),
    shade40 = Color(0x66000000),
    shade80 = Color(0xcc000000);

/// The page background fading into art: [bg] at a given opacity.
const bgClear = Color(0x000e0d0c),
    bg20 = Color(0x330e0d0c),
    bg25 = Color(0x400e0d0c),
    bg30 = Color(0x500e0d0c),
    bg60 = Color(0x990e0d0c),
    bg85 = Color(0xd90e0d0c),
    bg90 = Color(0xe60e0d0c);

/// [bgDeep] and [panel] at a given opacity, for plates over video.
const bgDeepClear = Color(0x00080707),
    bgDeep70 = Color(0xb3080707),
    bgDeep80 = Color(0xcc080707),
    bgDeep90 = Color(0xe6080707),
    panel90 = Color(0xe6191614);

/// Window buttons drawn the way each desktop draws its own.
abstract final class WindowColors {
  static const hover = Color(0x1affffff),
      pressed = Color(0x33ffffff),
      windowsClose = Color(0xffc42b1c),
      kdeClose = Color(0xffda4453),
      kdeIcon = Color(0xffeff0f1);
}

/// Corner radii: four steps and a circle, then the role each part of the
/// app uses. Parts pick a role, never a number.
abstract final class KageRadius {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0;

  /// Circle or capsule: avatars, player transport, switch, slider thumb,
  /// count badges, pager dots.
  static const full = 999.0;

  /// A whole page while a back swipe holds it, like the corners of a phone.
  static const swiped = 28.0;

  // Controls.
  static const button = sm;
  static const tab = sm;
  static const chip = sm;
  static const toast = sm;
  static const input = sm;

  /// Segment inside a segmented plate: its corner less the 2 px padding.
  static const segment = input - 2;

  // Artwork. Never rounder than md.
  static const poster = md;
  static const thumb = sm;
  static const tag = xs;
  static const spine = xs;

  // Surfaces.
  static const tile = md;
  static const panel = lg;
  static const menu = md;
  static const navBar = lg;

  /// Tile inside the nav bar: the bar's corner less its 4 px padding,
  /// which leaves each tab a 48 px touch target.
  static const navTile = navBar - 4;
  static const dialog = lg;
  static const sheet = lg;

  /// A bento and the tray in it.
  static const bento = 20.0, bentoTray = 13.0;

  /// The 完 stamp's frame on the end screen.
  static const stamp = lg;

  /// Thin bars: tab underlines, seek rails, battery outline.
  static const mark = 2.0, track = 3.0;
}

/// Spacing scale, 4-based.
abstract final class KageSpace {
  static const s1 = 4.0,
      s2 = 8.0,
      s3 = 12.0,
      s4 = 16.0,
      s5 = 24.0,
      s6 = 32.0,
      s7 = 48.0,
      s8 = 64.0;

  /// How much of a scroll view stays in sight past the control a remote is
  /// on.
  static const peek = .1;
}

/// Durations and curves.
abstract final class KageMotion {
  static const fast = Duration(milliseconds: 100),
      base = Duration(milliseconds: 200),
      slow = Duration(milliseconds: 320);
  static const enter = Curves.easeOutCubic, exit = Curves.easeInCubic;

  /// A page coming in on a phone, any page going away, and how far to the
  /// side it starts, in parts of its width.
  static const page = Duration(milliseconds: 240),
      pageBack = Duration(milliseconds: 180);
  static const pageSide = Offset(.07, 0);

  /// How long a search waits for the next letter.
  static const typing = Duration(milliseconds: 450);

  /// A title the ruler summoned rising on Home.
  static const arrive = Duration(milliseconds: 900);

  /// The doors of a gate swinging open, and how they do.
  static const gate = Duration(milliseconds: 1500);
  static const gateSwing = Curves.easeOutCubic;

  /// How long the logo and "Hold to send" are held.
  static const hold = Duration(milliseconds: 1100);

  /// The page breaking open and the ruler's world rising behind it.
  static const throne = Duration(milliseconds: 1900);

  /// The ruler's big seal coming down on their world, and the wave it sends.
  static const strike = Duration(milliseconds: 2600);

  /// Everybody's windows around that world, until they are gone again.
  static const windows = Duration(milliseconds: 7200);

  /// A page of the book of someone's year turning over, and how it does.
  static const pageTurn = Duration(milliseconds: 750);
  static const pageSwing = Curves.easeInOutCubic;

  /// The red thread being drawn together and tied with its bow.
  static const knot = Duration(milliseconds: 1200);

  /// The shop curtain coming down after an evening.
  static const curtain = Duration(milliseconds: 900);

  /// A look coming into an open app, from the first tile to the last.
  static const arrival = Duration(milliseconds: 4800);

  /// A slip of paper coming out of the fortune box and unfolding.
  static const slip = Duration(milliseconds: 1400);

  /// A fish out of the pond, and a cork on its way to the shelf.
  static const scoop = Duration(milliseconds: 700),
      cork = Duration(milliseconds: 220);

  /// How long snow and the like come down after the last touch, and how they
  /// thin out.
  static const drift = Duration(seconds: 45), driftSink = Duration(seconds: 4);

  /// How long a card stays that tells something on a TV.
  static const told = Duration(seconds: 8);

  /// Moving something already on screen, such as scrolling it into view.
  static const move = Curves.ease;

  /// Scrolling after a remote: there in about a fifth of a second, without
  /// swinging past.
  static final glide = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 780,
  );

  /// How hard the focus frame is pulled to the control it goes to: most of
  /// the way in a tenth of a second.
  static const frame = 36.0;

  /// The soonest a held arrow takes its next step, along a row and between
  /// rows. Some remotes repeat faster than the eye follows.
  static const heldAcross = Duration(milliseconds: 90),
      heldDown = Duration(milliseconds: 130);

  /// Something pushed that does not give way.
  static const springBack = Curves.easeOutBack;

  /// How long a new card in the pile above the tabs is up from behind.
  static const lookOut = Duration(seconds: 3);

  /// Lightning, from the first flash until its light is gone.
  static const lightning = Duration(milliseconds: 900);

  /// Slow crossfades between big pictures, such as hero banners.
  static const hero = Duration(milliseconds: 600);

  /// One sweep of a loading skeleton.
  static const shimmer = Duration(milliseconds: 1500);

  /// A finished show: gold mends its cover and 完 lands on it, and how long
  /// both stay.
  static const stamp = Duration(milliseconds: 1200),
      stampHold = Duration(milliseconds: 2300);
  static const stampLand = Curves.easeOutBack;

  /// The paper seal of a locked profile: one tear, all of them heating up
  /// while the code is checked, gold mending them after a wrong one, and the
  /// right one melting it away.
  static const sealTear = Duration(milliseconds: 180),
      sealGlow = Duration(milliseconds: 700),
      sealMend = Duration(milliseconds: 1000),
      sealBurn = Duration(milliseconds: 1700);

  /// The same melt, with the cover turning over behind it.
  static const sealOpen = Duration(milliseconds: 2300);
  static const sealCatch = Curves.easeInSine;

  /// How long a fire on a page keeps its flames, one that lasts keeps them,
  /// and how they sink to a glow.
  static const fireBurn = Duration(seconds: 20),
      fireLast = Duration(minutes: 10),
      fireSink = Duration(milliseconds: 1500);

  /// How long a code whose length is not known yet waits for another arrow.
  static const codePause = Duration(milliseconds: 1500);

  /// The picture moving to the corner as the credits of a finale start.
  static const shrink = Duration(milliseconds: 700);

  /// The line between a picture before and after coming in from the side.
  static const compare = Duration(milliseconds: 1100);

  /// How long the quiet end waits before going back to the page.
  static const quietEnd = Duration(seconds: 6);
}

/// Colour names that local variables tend to shadow (a `danger` flag).
abstract final class KageColors {
  static const danger = Color(0xffe5604a);
}

/// The screen a text size is chosen for. Desktop sizes are in the scaled
/// 1920 × 1080 window canvas, TV sizes in the 1600 × 900 TV canvas; the
/// desktop launcher is not scaled and uses [KageType.launcher].
enum TypeScreen { phone, desktop, tv }

/// Named text sizes with one column per screen. Every size respects the
/// screen's legibility floor, which is checked by a test rather than
/// silently raised at runtime.
enum TextRole { display, title, heading, body, label, meta, kicker }

abstract final class KageType {
  /// The smallest text each screen shows. Desktop sits close to the viewer,
  /// so it reads smaller text than a TV across the room.
  static const floor = {
    TypeScreen.phone: 15.0,
    TypeScreen.desktop: 17.0,
    TypeScreen.tv: 20.0,
  };

  /// The unscaled desktop launcher window.
  static const launcher = 13.0;

  /// Mono kickers ("EP 03 · 17 MIN LEFT") may sit below the phone floor:
  /// a few uppercase characters stay readable at 12.
  static const phoneKicker = 12.0;

  static const sizes = {
    TextRole.display: (phone: 30.0, desktop: 56.0, tv: 48.0),
    TextRole.title: (phone: 22.0, desktop: 32.0, tv: 32.0),
    TextRole.heading: (phone: 18.0, desktop: 24.0, tv: 26.0),
    TextRole.body: (phone: 15.0, desktop: 18.0, tv: 22.0),
    TextRole.label: (phone: 15.0, desktop: 17.0, tv: 22.0),
    TextRole.meta: (phone: 15.0, desktop: 17.0, tv: 20.0),
    TextRole.kicker: (phone: 12.0, desktop: 17.0, tv: 20.0),
  };

  static double size(TextRole role, TypeScreen screen) {
    final s = sizes[role]!;
    return switch (screen) {
      TypeScreen.phone => s.phone,
      TypeScreen.desktop => s.desktop,
      TypeScreen.tv => s.tv,
    };
  }
}
