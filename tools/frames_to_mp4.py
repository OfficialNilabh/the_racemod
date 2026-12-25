"""Image sequence -> H.264 mp4 with Blender's own ffmpeg (no ffmpeg install needed).
  blender -b --factory-startup --python tools/frames_to_mp4.py -- <out.mp4> <fps> <frame glob> [<frame glob> ...]
Several globs are played one after another."""
import bpy, sys, glob, os
args = sys.argv[sys.argv.index('--') + 1:]
out, fps, globs = args[0], int(args[1]), args[2:]
files = []
for g in globs:
    files += sorted(glob.glob(g))
sc = bpy.context.scene
sc.render.fps = fps
img = bpy.data.images.load(files[0])
w, h = img.size
sc.render.resolution_x, sc.render.resolution_y = w, h
sc.render.resolution_percentage = 100
se = sc.sequence_editor_create()
strips = se.strips if hasattr(se, 'strips') else se.sequences
frame = 1
d = os.path.dirname(files[0])
st = strips.new_image(name='seq', filepath=files[0], channel=1, frame_start=1)
for f in files[1:]:
    st.elements.append(os.path.basename(f)) if os.path.dirname(f) == d else None
st.directory = d + os.sep
sc.frame_start, sc.frame_end = 1, len(st.elements)
if hasattr(sc.render.image_settings, 'media_type'):
    sc.render.image_settings.media_type = 'VIDEO'
sc.render.image_settings.file_format = 'FFMPEG'
sc.render.ffmpeg.format = 'MPEG4'
sc.render.ffmpeg.codec = 'H264'
sc.render.ffmpeg.constant_rate_factor = 'HIGH'
sc.render.filepath = out
bpy.ops.render.render(animation=True)
print('VIDEO', out, len(st.elements), 'frames', w, h)
