#include "../src/motion.hpp"
#include <cassert>

int main() {
    Motion m;
    double x=5,y=2;
    for (int i=0;i<15;++i) {
        assert(m.slide(x,y,i*0.016,false));
        assert(m.pinch(i%2 ? 0.004 : -0.004,i*0.016)==0);
    }
    m.release(0.24);
    assert(m.advance(0.256,x,y) && x>0 && y>0);
    double first=x;
    assert(m.advance(0.272,x,y) && x<first);
    m.fresh();
    assert(!m.advance(0.3,x,y));
    assert(m.pinch(0.005,0.27)==0 && m.pinch(-0.004,0.28)==0);
    assert(m.pinch(0.03,0.30)>0);
    x=1;y=0;assert(!m.slide(x,y,0.31,false));
    x=6;assert(m.slide(x,y,0.32,false) && x>0);
    assert(m.pinch(-0.04,0.33)<0);
    x=1;assert(m.slide(x,y,0.35,true));
    m.release(0.65);
    assert(!m.advance(0.7,x,y));

    for (double sign : {-1.0, 1.0}) {
        m.fresh();
        for (int i=0;i<5;++i) m.pinch(sign*0.036,i*0.016);
        m.release(0.065);
        double total=0, previous=1;
        for (int i=1;i<=18;++i) {
            if (!m.advance(0.065+i*0.016,x,y)) break;
            assert(sign*x>0 && y==0 && std::abs(x)<previous);
            previous=std::abs(x); total+=previous;
        }
        assert(total>0 && std::expm1(total)<0.03);
    }
    m.fresh(); m.pinch(0.04,0); m.pinch(0.02,0.016);
    m.release(0.2);
    assert(!m.advance(0.216,x,y)); // Pause, then lift: no extra zoom.
    m.fresh(); m.pinch(0.04,0); m.pinch(0.02,0.016);
    m.release(0.017); x=10; y=0;
    assert(m.slide(x,y,0.02,false) && !m.advance(0.04,x,y));
}
