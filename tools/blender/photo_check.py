# Lines a real photo up with a render by two matching points and stacks them: photo, render, half-and-half.
# blender -b --factory-startup --python tools/blender/photo_check.py -- <photo> <render> <out.png> px1,py1,px2,py2 rx1,ry1,rx2,ry2 [flip]
# Points are pixels from the top left: both hub centers for a side view, both outer lamp corners for a front or rear view.
# flip mirrors the photo first, so give its points as they are in the file. Photos stay in refs/, which git ignores.
import bpy, sys
import numpy as np

a = sys.argv[sys.argv.index("--") + 1:]
def load(path):
    im = bpy.data.images.load(path); im.colorspace_settings.name = "Non-Color"; w, h = im.size
    px = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)[::-1]; al = px[..., 3:]
    return px[..., :3] * al + .75 * (1 - al)
photo, render = load(a[0]), load(a[1])
P, R = (np.array([float(v) for v in s.split(",")]).reshape(2, 2) for s in a[3:5])
if "flip" in a[5:]:
    photo = photo[:, ::-1]; P[:, 0] = photo.shape[1] - 1 - P[:, 0]
    if (P[1, 0] - P[0, 0]) * (R[1, 0] - R[0, 0]) < 0: P = P[::-1]
# similarity that takes render pixels to photo pixels, as complex numbers
c = lambda p: p[0] + 1j * p[1]
m = (c(P[1]) - c(P[0])) / (c(R[1]) - c(R[0])); k = c(P[0]) - m * c(R[0])
h, w = render.shape[:2]; yy, xx = np.mgrid[0:h, 0:w]; q = m * (xx + 1j * yy) + k
x, y = q.real, q.imag; ok = (x >= 0) & (y >= 0) & (x < photo.shape[1] - 1) & (y < photo.shape[0] - 1)
x, y = np.clip(x, 0, photo.shape[1] - 2), np.clip(y, 0, photo.shape[0] - 2); x0, y0 = x.astype(int), y.astype(int); fx, fy = (x - x0)[..., None], (y - y0)[..., None]
fit = (photo[y0, x0] * (1 - fx) + photo[y0, x0 + 1] * fx) * (1 - fy) + (photo[y0 + 1, x0] * (1 - fx) + photo[y0 + 1, x0 + 1] * fx) * fy
fit[~ok] = .5
def grid(im):  # faint lines every tenth, to compare positions between rows
    im = im.copy()
    for i in range(1, 10): im[:, w * i // 10] = im[:, w * i // 10] * .6 + np.array([.4, 0, .4]); im[h * i // 10] = im[h * i // 10] * .6 + np.array([.4, 0, .4])
    return im
out = np.concatenate([grid(fit), grid(render), fit * .5 + render * .5]); H = out.shape[0]
im = bpy.data.images.new("out", w, H); im.colorspace_settings.name = "Non-Color"
im.pixels.foreach_set(np.concatenate([out, np.ones((H, w, 1))], -1)[::-1].astype(np.float32).ravel())
im.filepath_raw = a[2]; im.file_format = "PNG"; im.save()
print("CHECK photo scale", round(abs(m), 3), "turned", round(float(np.degrees(np.angle(m))), 2), "degrees ->", a[2])
