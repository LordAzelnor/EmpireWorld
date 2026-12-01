// Bake the SVG even-odd fill rule with GLU. No native dependency in the game client.
#include <GL/glu.h>
#include <array>
#include <deque>
#include <vector>

using Point = std::array<double, 3>;
struct Polygon {
    std::deque<Point> points;
    std::vector<Point> strip, triangles;
    GLenum mode;
    GLenum error = 0;
};
static void begin(GLenum mode, Polygon* p) { p->mode = mode; p->strip.clear(); }
static void vertex(Point* v, Polygon* p) {
    auto& s = p->strip;
    s.push_back(*v);
    size_t n = s.size();
    if (n < 3 || (p->mode == GL_TRIANGLES && n % 3)) return;
    auto& t = p->triangles;
    t.push_back(p->mode == GL_TRIANGLE_FAN ? s.front() : s[n-3]);
    t.push_back(s[n-2]);
    t.push_back(s[n-1]);
}
static void combine(double pos[3], void* [4], float [4], void** out, Polygon* p) {
    p->points.push_back({pos[0], pos[1], 0});
    *out = &p->points.back();
}
static void error(GLenum code, Polygon* p) { p->error = code; }
extern "C" int tessellate(const int* xy, const int* counts, int rings, void (*emit)(double,double)) {
    Polygon p;
    auto* tess = gluNewTess();
    gluTessCallback(tess, GLU_TESS_BEGIN_DATA, (_GLUfuncptr)begin);
    gluTessCallback(tess, GLU_TESS_VERTEX_DATA, (_GLUfuncptr)vertex);
    gluTessCallback(tess, GLU_TESS_COMBINE_DATA, (_GLUfuncptr)combine);
    gluTessCallback(tess, GLU_TESS_ERROR_DATA, (_GLUfuncptr)error);
    gluTessProperty(tess, GLU_TESS_WINDING_RULE, GLU_TESS_WINDING_ODD);
    gluTessNormal(tess, 0, 0, 1);
    gluTessBeginPolygon(tess, &p);
    for (int i=0; i<rings; ++i) {
        gluTessBeginContour(tess);
        for (int j=0; j<counts[i]; ++j, xy+=2) {
            p.points.push_back({double(xy[0]), double(xy[1]), 0});
            auto& v = p.points.back();
            gluTessVertex(tess, v.data(), &v);
        }
        gluTessEndContour(tess);
    }
    gluTessEndPolygon(tess);
    gluDeleteTess(tess);
    for (const auto& v : p.triangles) emit(v[0], v[1]);
    return int(p.error);
}
