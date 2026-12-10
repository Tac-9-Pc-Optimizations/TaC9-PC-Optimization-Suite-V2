"""Register the photographed wet shoulders to their five stationary letter lips."""
import cv2
import numpy as np


LIP_OFFSETS = [(532, 550), (827, 556), (1422, 556), (1885, 567), (2219, 556)]


def smooth(value):
    value = np.clip(value, 0., 1.)
    return value * value * (3. - 2. * value)


def sample(reference, x, y):
    return cv2.remap(reference, x.astype('float32'), y.astype('float32'),
                     cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)


def inlay_shoulders(art, rect, reference, original_regions):
    """Shape a contiguous native-photo socket on the letter underneath each hanging drop."""
    for i, (offset_x, offset_y) in enumerate(LIP_OFFSETS):
        blue = i % 2 == 0
        donor = original_regions[2 if blue else 0]
        ax, ay, aw, ah = donor['rect']
        rx, ry = donor['root']
        width = 100 if blue else 85
        height = round(ah * width / aw)
        root_x = rect[0] + offset_x + (rx - ax) * width / aw
        root_y = rect[1] + offset_y
        left, top = round(root_x) - 101, root_y - 78
        patch = art[top:top + 139, left:left + 201]
        yy, xx = np.mgrid[:patch.shape[0], :patch.shape[1]]
        dx, dy = xx + left - root_x, yy + top - root_y
        dst = patch[:, :, :3].astype('float32')
        inside = smooth((patch[:, :, 3].astype('float32') - 6.) / 200.)
        if i == 2:
            # Continue the native cobalt pool on the I into its already registered
            # outlet. This short diagonal inlay is clipped to the original heel.
            local_x = dx + 9 - dy * .38
            radius = (local_x / 49.) ** 2 + ((dy + 1.) / 52.) ** 2
            wet = smooth((1.25 - radius) / .58) * inside
            color = sample(reference, rx + local_x * .27, ry - 20 + dy * .16)
            dst += (color - dst) * wet[:, :, None]
        # The rolled shoulder is taken from directly above this exact donor neck.
        # The source's warm and blue specular lines therefore meet the drop at
        # the same subpixel location on each side of its narrow stem.
        sx = rx + dx * aw / width
        sy = ry + dy * ah / height
        color = sample(reference, sx, sy)
        radius = ((dx + 8 + dy * .17) / (55 if blue else 50)) ** 2 + ((dy - 3) / 28.) ** 2
        coverage = smooth((1. - radius) / .79) * inside
        # Keep the dark environment out of the letter below the neck, and let
        # the pre-existing rim supply its own material toward the outside.
        band_width = np.clip(28. - dy * .84, 10., 57.)
        coverage *= smooth((band_width + 22. - np.abs(dx)) / 21.)
        coverage *= 1. - smooth((dy - 2.) / 21.)
        coverage *= (.72, .73, .86, .67, .57)[i]
        if i == 3:
            # The genuine T ends on a slanted, split chrome corner. Join its
            # two tiny facets with the actual T donor's gold film, retaining
            # the original asymmetry and the registered exit below its lip.
            rows = [-27., -20., -12., -3., 5., 14., 23., 29.]
            lo = np.interp(dy, rows, [-22,-26,-26,-24,-23,-18,-16,-12])
            hi = np.interp(dy, rows, [-10,-6,1,9,12,13,12,7])
            film = smooth((dx-lo)/5.) * smooth((hi-dx)/4.)
            film *= smooth((dy+27.)/11.)*(1.-smooth((dy-16.)/13.))
            coverage = np.maximum(coverage, film)
            patch[:, :, 3] = np.maximum(patch[:, :, 3], np.rint(255*film).astype('uint8'))
        dst += (color - dst) * coverage[:, :, None]
        patch[:, :, :3] = np.clip(np.rint(dst), 0, 255).astype('uint8')


def composite_pendant(destination, droplet):
    """Blend the photographed neck progressively through the existing parent material."""
    alpha = droplet[:, :, 3].astype('float32') / 255.
    h, w = alpha.shape
    y, x = np.mgrid[:h, :w]
    transverse = np.abs((x - .48 * w) / (.5 * w))
    # A curved shoulder follows the photographed meniscus, unlike a scanline cut.
    wet = smooth((y - 2. + 5. * (1 - transverse ** 2)) / (26. + 7. * transverse))
    host = destination[:, :, 3].astype('float32') / 255.
    air = smooth((y - 1. - 4. * transverse) / 14.)
    a = alpha * (host * wet + (1. - host) * air)
    destination[:, :, :3] = np.clip(np.rint(destination[:, :, :3]*(1.-a[:, :, None])
                                                   + droplet[:, :, :3]*a[:, :, None]), 0, 255)
    destination[:, :, 3] = np.maximum(destination[:, :, 3], np.rint(255.*alpha*air).astype('uint8'))
