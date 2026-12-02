/// The 32 plantar-pressure points of the training insole (Zenodo 19662017
/// sensor map), in the canonical **right-foot frame** the heatmap draws:
/// `x` 0 = medial edge … 1 = lateral edge, `y` 0 = toe tip … 1 = heel, both
/// relative to the foot outline's bounding box. A left foot is the mirror
/// image (the heatmap painter flips it, as it does for the 3-point mode).
///
/// Index = the right-insole sensor number of the dataset's map; the left
/// insole's sensors were re-indexed to their mirror-image right-foot point.
const List<({double x, double y})> kPressurePoints32 = [
  (x: 0.7607, y: 0.6172),
  (x: 0.7381, y: 0.6990),
  (x: 0.7284, y: 0.7809),
  (x: 0.7542, y: 0.5365),
  (x: 0.5699, y: 0.3991),
  (x: 0.8868, y: 0.3812),
  (x: 0.7898, y: 0.4567),
  (x: 0.8836, y: 0.3067),
  (x: 0.6022, y: 0.2564),
  (x: 0.6605, y: 0.3330),
  (x: 0.4163, y: 0.3456),
  (x: 0.8173, y: 0.2249),
  (x: 0.4034, y: 0.1158),
  (x: 0.7235, y: 0.1431),
  (x: 0.5489, y: 0.1840),
  (x: 0.5941, y: 0.0781),
  (x: 0.6524, y: 0.9476),
  (x: 0.4971, y: 0.7400),
  (x: 0.5101, y: 0.8176),
  (x: 0.7203, y: 0.8700),
  (x: 0.3419, y: 0.9508),
  (x: 0.2966, y: 0.8648),
  (x: 0.3193, y: 0.7746),
  (x: 0.5036, y: 0.8921),
  (x: 0.3516, y: 0.2711),
  (x: 0.1673, y: 0.3130),
  (x: 0.2158, y: 0.3980),
  (x: 0.1188, y: 0.2427),
  (x: 0.2093, y: 0.0844),
  (x: 0.3322, y: 0.1924),
  (x: 0.1447, y: 0.1578),
  (x: 0.4001, y: 0.0372),
];

/// Number of pressure points the reconstruction model predicts.
const int kPressurePointCount = 32;
