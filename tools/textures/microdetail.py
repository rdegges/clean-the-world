"""Seamless linear detail map. RG slope, B roughness variation, A pore visibility."""
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

rng = np.random.default_rng(511)
size = 1024


def field(sigma):
    a = gaussian_filter(rng.standard_normal((size, size)), sigma, mode="wrap")
    return a / a.std()


grain = field(.72)
pits = np.maximum(0, field(2.3) + .35 * field(7) - 1.38)
scuffs = np.maximum(0, field((.84, 14)) - 1.55)
height = .28 * grain + .42 * field(2) - 2.4 * pits - .64 * scuffs
slope = [(np.roll(height, 1, i) - np.roll(height, -1, i)) * .31 + .5 for i in (1, 0)]
rough = .5 + .095 * grain + .13 * field(9) + .085 * field(34) + .28 * scuffs
visibility = 1 - .63 * pits - .13 * scuffs
rgba = np.stack([*slope, rough, visibility], axis=-1)
Image.fromarray(np.rint(255 * rgba.clip(0, 1)).astype('uint8')).save('game/assets/textures/microdetail.png')
