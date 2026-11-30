import math, subprocess, sys
S = 1.35; W, H = 19, 30
arrow = [(x*S+1, y*S+1) for x,y in [(0,0),(0,17),(4,13),(7,20),(9.4,19),(6.4,12.2),(12,12.2)]]
def inside(px, py):
    c = False; n = len(arrow)
    for i in range(n):
        x1,y1 = arrow[i]; x2,y2 = arrow[(i+1)%n]
        if (y1 > py) != (y2 > py) and px < (x2-x1)*(py-y1)/(y2-y1)+x1: c = not c
    return c
def edge_dist(px, py):
    d = 1e9; n = len(arrow)
    for i in range(n):
        x1,y1 = arrow[i]; x2,y2 = arrow[(i+1)%n]
        dx, dy = x2-x1, y2-y1; t = max(0, min(1, ((px-x1)*dx+(py-y1)*dy)/(dx*dx+dy*dy)))
        d = min(d, math.hypot(px-(x1+t*dx), py-(y1+t*dy)))
    return d
buf = bytearray()
for y in range(H):
    for x in range(W):
        px, py = x+0.5, y+0.5
        if inside(px, py): buf += bytes((255,255,255,255)) if edge_dist(px, py) > 1.0 else bytes((17,20,24,255))
        else: buf += bytes((0,0,0,0))
subprocess.run(["ffmpeg","-v","error","-y","-f","rawvideo","-pix_fmt","rgba","-s",f"{W}x{H}","-i","-","-frames:v","1",sys.argv[1]], input=bytes(buf), check=True)
