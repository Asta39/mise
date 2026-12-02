/// One ingredient line. Art = Magnific-generated cut-outs (assets/art).
class Ing {
  const Ing(this.art, this.name, this.metric, this.us, {this.alt});

  /// Cut-out image of the ingredient, transparent background, square canvas.
  final String art;
  final String name;
  final String metric;
  final String us;

  /// Original (US) name when we show the Kenyan one.
  final String? alt;
}

const ingredients = <Ing>[
  Ing('assets/art/spaghetti.png', 'spaghetti', '200 g', '7 oz'),
  Ing('assets/art/butter.png', 'butter, cubed', '113 g', '1 stick'),
  Ing('assets/art/garlic.png', 'garlic, minced', '6 cloves', '6 cloves'),
  Ing('assets/art/dhania.png', 'dhania, chopped', '15 g', '½ cup', alt: 'cilantro'),
  Ing('assets/art/parmesan.png', 'parmesan, grated', '50 g', '½ cup'),
  Ing('assets/art/chilli.png', 'chilli flakes', '2 g', '1 tsp'),
  Ing('assets/art/lemon.png', 'lemon, juiced', '30 ml', '2 tbsp'),
  Ing('assets/art/cream.png', 'cream', '120 ml', '½ cup'),
];

const salt = Ing('assets/art/salt.png', 'salt', 'to taste', 'to taste');

/// Everything the loader can drop into bowls.
const pantry = [...ingredients, salt];

/// Prep bowls for the loader, one per import stage.
const bowls = [
  'assets/art/bowl-butter.png',
  'assets/art/bowl-powder.png',
  'assets/art/bowl-dhania.png',
  'assets/art/bowl-peach.png',
];
