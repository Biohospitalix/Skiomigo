package fr.jgrosjean.skiomigo;

import java.nio.*;
import java.util.*;
import java.util.stream.IntStream;

/** Décor de la piste en mètres, remis à Godot en tampons. Portage de SkiWorld.
 *  L'est est +X, l'altitude +Y et le sud +Z. Grille un peu plus large que sur iPhone. */
final class Scenery {
    static final class Mesh {
        private float[] points=new float[3072],normals=new float[3072],uv=new float[0];
        private int[] faces=new int[0];
        int count,flat,corners;
        /** Nature du sol par sommet : forêt, sol nu, eau, puis ville (au-dessus de 128) ou glacier (en dessous). */
        private byte[] soil=new byte[0];
        private void grow(){if(3*count+9>points.length){points=Arrays.copyOf(points,points.length*2);normals=Arrays.copyOf(normals,normals.length*2);}}
        int add(float x,float y,float z,float nx,float ny,float nz){
            grow();
            int i=3*count;
            points[i]=x;points[i+1]=y;points[i+2]=z;normals[i]=nx;normals[i+1]=ny;normals[i+2]=nz;
            return count++;
        }
        void uv(double u,double v){
            if(2*flat+2>uv.length)uv=Arrays.copyOf(uv,Math.max(2048,uv.length*2));
            uv[2*flat]=(float)u;uv[2*flat+++1]=(float)v;
        }
        void soil(int vertex,float[] land,float bare){
            int i=4*vertex;
            if(i+4>soil.length)soil=Arrays.copyOf(soil,Math.max(4096,Math.max(i+4,soil.length*2)));
            soil[i]=unit8(land[0]);soil[i+1]=unit8(bare);soil[i+2]=unit8(land[1]);soil[i+3]=(byte)Math.round(128+127*Math.max(-1,Math.min(1,land[2]-land[3])));
        }
        /** Neige à travailler : part damée, hauteur de la neige, creux ou crête. */
        void tint(int vertex,float a,float b,float c){
            int i=4*vertex;
            if(i+4>soil.length)soil=Arrays.copyOf(soil,Math.max(4096,Math.max(i+4,soil.length*2)));
            soil[i]=unit8(a);soil[i+1]=unit8(b);soil[i+2]=unit8(c);soil[i+3]=-1;
        }
        /** Même sommet, plus haut ou plus bas. */
        void copy(int from,float lift){
            int to=add(points[3*from],points[3*from+1]+lift,points[3*from+2],normals[3*from],normals[3*from+1],normals[3*from+2]);
            if(4*to+4>soil.length)soil=Arrays.copyOf(soil,Math.max(4*to+4,soil.length*2));
            System.arraycopy(soil,4*from,soil,4*to,4);
        }
        private static byte unit8(float v){return (byte)Math.round(255*Math.max(0,Math.min(1,v)));}
        void face(int a,int b,int c){
            if(corners+3>faces.length)faces=Arrays.copyOf(faces,Math.max(3072,faces.length*2));
            faces[corners++]=a;faces[corners++]=b;faces[corners++]=c;
        }
        /** Triangle plat. L'ordre est inversé : Godot voit la face dans le sens horaire. */
        boolean triangle(float[] a,float[] b,float[] c){
            float[] n=cross(sub(b,a),sub(c,a));
            float l=dot(n,n);
            if(!(l>.00001f))return false;
            n=mul(n,(float)(1/Math.sqrt(l)));
            for(float[] p:new float[][]{a,c,b})add(p[0],p[1],p[2],n[0],n[1],n[2]);
            return true;
        }
        void quad(float[] a,float[] b,float[] c,float[] d){triangle(a,b,c);triangle(a,c,d);}
        void beam(float[] a,float[] b,float radius){
            float[] axis=sub(b,a);
            if(!(dot(axis,axis)>.001f))return;
            float[] d=unit(axis);
            float[] x=mul(unit(cross(d,Math.abs(d[1])>.9?new float[]{1,0,0}:UP)),radius), y=cross(d,x);
            float[] s=add3(x,y),t=sub(x,y);
            quad(sub(a,s),sub(b,s),add3(b,t),add3(a,t));
            quad(sub(a,t),add3(a,s),add3(b,s),sub(b,t));
            quad(sub(a,s),sub(a,t),sub(b,t),sub(b,s));
            quad(add3(a,t),add3(b,t),add3(b,s),add3(a,s));
            quad(sub(b,s),sub(b,t),add3(b,s),add3(b,t));
            quad(sub(a,s),add3(a,t),add3(a,s),sub(a,t));
        }
        /** Une normale par sommet, somme des faces voisines. Seulement pour les maillages indexés. */
        void soften(){
            Arrays.fill(normals,0,3*count,0);
            for(int i=0;i<corners;i+=3){
                float[] a=at(faces[i]),b=at(faces[i+2]),c=at(faces[i+1]),n=cross(sub(b,a),sub(c,a));
                float l=(float)Math.sqrt(dot(n,n));
                if(l<.003f)continue;
                for(int k=0;k<3;k++)for(int j=0;j<3;j++)normals[3*faces[i+k]+j]+=n[j]/l;
            }
            for(int i=0;i<count;i++){
                float l=(float)Math.sqrt(normals[3*i]*normals[3*i]+normals[3*i+1]*normals[3*i+1]+normals[3*i+2]*normals[3*i+2]);
                if(l<.01f){normals[3*i+1]=1;l=1;}
                for(int j=0;j<3;j++)normals[3*i+j]/=l;
            }
        }
        float[] at(int i){return new float[]{points[3*i],points[3*i+1],points[3*i+2]};}
        byte[] points(){return bytes(points,3*count);}
        byte[] normals(){return bytes(normals,3*count);}
        byte[] uv(){return bytes(uv,2*flat);}
        /** Vide pour tout ce qui n'est pas du sol naturel. */
        byte[] soil(){return Arrays.copyOf(soil,soil.length==0?0:4*count);}
        byte[] faces(){ByteBuffer b=ByteBuffer.allocate(4*corners).order(ByteOrder.LITTLE_ENDIAN);b.asIntBuffer().put(faces,0,corners);return b.array();}
    }
    static byte[] bytes(float[] values,int n){ByteBuffer b=ByteBuffer.allocate(4*n).order(ByteOrder.LITTLE_ENDIAN);b.asFloatBuffer().put(values,0,n);return b.array();}
    static final float[] UP={0,1,0};
    static float[] v(double x,double y,double z){return new float[]{(float)x,(float)y,(float)z};}
    static float[] add3(float[] a,float[] b){return new float[]{a[0]+b[0],a[1]+b[1],a[2]+b[2]};}
    static float[] sub(float[] a,float[] b){return new float[]{a[0]-b[0],a[1]-b[1],a[2]-b[2]};}
    static float[] mul(float[] a,float k){return new float[]{a[0]*k,a[1]*k,a[2]*k};}
    static float[] up(float[] a,double h){return new float[]{a[0],(float)(a[1]+h),a[2]};}
    static float dot(float[] a,float[] b){return a[0]*b[0]+a[1]*b[1]+a[2]*b[2];}
    static float[] cross(float[] a,float[] b){return new float[]{a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]};}
    static float[] unit(float[] a){return mul(a,(float)(1/Math.max(1e-9,Math.sqrt(dot(a,a)))));}
    private static float smooth(float a,float b,float x){float t=Math.max(0,Math.min(1,(x-a)/(b-a)));return t*t*(3-2*t);}

    static final class Frame {
        final float[] center,right;
        Frame(float[] center,float[] right){this.center=center;this.right=right;}
        float[] lane(double offset){return add3(center,mul(right,(float)offset*9));}
    }

    final Map<String,Mesh> meshes=new LinkedHashMap<>();
    /** Transformations de sapins par carré de 250 m, prêtes pour MultiMesh. */
    final List<float[]> near=new ArrayList<>(),far=new ArrayList<>();
    final float[] centers,rights,exposure;
    /** Teinte des parois selon le massif. */
    final float[] rock;
    private final Slope course;
    private final Relief dem;
    private final Frame[] frames;
    final Frame[] full;
    final double length;
    Resort.Place place=Resort.Place.WILD;
    private final double base;
    /** Dans les vallées basses, la neige ne tient plus, toujours bien en dessous de la piste. */
    private final float lowland;
    private final Map<Long,int[]> road=new HashMap<>();

    Mesh mesh(String name){return meshes.computeIfAbsent(name,k->new Mesh());}
    private static void check()throws InterruptedException{if(Thread.interrupted())throw new InterruptedException();}

    private Frame frame(double d){
        float pos=(float)Math.min(1,Math.max(0,d/course.length))*(frames.length-1);
        int i=Math.min(frames.length-2,(int)pos);
        float t=pos-i;
        Frame a=frames[i],b=frames[i+1];
        return new Frame(add3(a.center,mul(sub(b.center,a.center),t)),add3(a.right,mul(sub(b.right,a.right),t)));
    }
    private Frame[] extend(Frame end,Frame inner){
        float fx=end.center[0]-inner.center[0],fz=end.center[2]-inner.center[2],l=(float)Math.hypot(fx,fz);
        if(l<=.1f)return new Frame[0];
        float fall=Math.max(-1.8f,Math.min(1.8f,(end.center[1]-inner.center[1])/l*3));
        Frame[] out=new Frame[12];
        for(int k=1;k<=12;k++){
            float x=end.center[0]+fx/l*3*k,z=end.center[2]+fz/l*3*k,natural=ground(x,z,0),along=end.center[1]+fall*k,w=k/12f;
            out[k-1]=new Frame(new float[]{x,along+(Math.max(along-4,Math.min(along+4,natural))-along)*w*w,z},end.right);
        }
        return out;
    }
    private float ground(float x,float z,double missing){
        double h=dem.height(x,z);
        return (float)(Double.isNaN(h)?missing:h-base);
    }
    private static long cell(float x,float z,int dx,int dz){return ((long)Math.floor(x/32)+dx)*1000000L+(long)Math.floor(z/32)+dz;}
    /** Distance à l'axe, altitude damée au plus près et rang du profil. Nul loin de la piste. */
    float[] axis(float x,float z){
        int[] near=road.get(cell(x,z,0,0));
        if(near==null)return null;
        float best=Float.POSITIVE_INFINITY;
        int index=0;
        for(int i:near){
            float[] c=full[i].center;
            float d=(c[0]-x)*(c[0]-x)+(c[2]-z)*(c[2]-z);
            if(d<best){best=d;index=i;}
        }
        float distance=Float.POSITIVE_INFINITY,height=0;
        for(int i=index-1;i<=index;i++)if(i>=0 && i<full.length-1){
            Frame a=full[i],b=full[i+1];
            float[] along=sub(b.center,a.center);
            float span=along[0]*along[0]+along[2]*along[2];
            float t=span>.0001f?Math.max(0,Math.min(1,((x-a.center[0])*along[0]+(z-a.center[2])*along[2])/span)):0;
            float[] c=add3(a.center,mul(along,t)),right=add3(a.right,mul(sub(b.right,a.right),t));
            float d=(float)Math.hypot(c[0]-x,c[2]-z);
            if(d<distance){
                distance=d;
                height=c[1]+right[1]*Math.max(-11,Math.min(11,(x-c[0])*right[0]+(z-c[2])*right[2]));
            }
        }
        return new float[]{distance,height,index};
    }
    /** Hauteur de neige du mode dameuse, nul dans une descente. */
    private final Groom.Ground ground;
    private final float snow;
    private float rise(Groom.Near near,float x,float z){return ground.bench(x,z,near)-(float)base+snow;}
    /** Pieds des pylônes dessinés : des obstacles pour la dameuse. */
    final List<float[]> pylons=new ArrayList<>();
    float clear(float[] p){float[] near=axis(p[0],p[2]);return near==null?100:near[0];}
    /** Sol affiché, NaN hors couverture. */
    float soil(float x,float z){return Double.isNaN(dem.height(x,z))?Float.NaN:ground!=null?rise(ground.plan.nearest(x,z),x,z):surface(x,z,axis(x,z));}
    /** Latitude et longitude vers mètres, altitude nulle. */
    float[] local(double lat,double lon){return v((lon-dem.longitude)*dem.scale,0,(dem.latitude-lat)*110540);}
    private float surface(float x,float z,float[] near){
        float natural=ground(x,z,-650);
        if(near==null || near[0]>=34)return natural;
        return near[1]+(natural-near[1])*smooth(11.2f,34,near[0]);
    }
    private static float[] ticks(float lo,float hi){
        lo-=160;hi+=160;
        float step=Math.max(8,(hi-lo)/240);
        List<Float> grid=new ArrayList<>();
        for(float v=lo;v<=hi;v+=step)grid.add(v);
        // Jusqu'à 500 m du tracé. Au-delà, voir panorama.
        for(int i=1;i<=17;i++){float d=i*i*1.192f;grid.add(lo-d);grid.add(hi+d);}
        Collections.sort(grid);
        float[] out=new float[grid.size()];
        for(int i=0;i<out.length;i++)out[i]=grid.get(i);
        return out;
    }

    Scenery(Slope course,Relief dem,List<Resort.Lift> lifts)throws InterruptedException{
        this.course=course;this.dem=dem;length=course.length;ground=null;snow=0;
        double first=dem.height(course.east[0],-course.north[0]);
        // Relief absent, trop éloigné du profil ou piste minuscule : décor déduit du profil seul.
        if(course.length<=35 || Double.isNaN(first) || Math.abs(first-course.altitude[0])>=180){dem.alone=course;first=course.altitude[0];}
        base=first;
        double lat=course.track[0],lon=course.track[1];
        rock=rock(lat,lon);
        double lowest=Double.POSITIVE_INFINITY;
        for(double v:course.altitude)lowest=Math.min(lowest,v);
        lowland=(float)(Math.min(900,lowest-200)*Math.max(0,Math.min(1,(58-lat)/8))-base);
        float[] c=dem.centers(course,base);
        int count=c.length/3-1;
        frames=new Frame[count+1];
        float[][] rights=new float[count+1][];
        float[] bank=new float[count+1];
        for(int i=0;i<=count;i++){
            int a=3*Math.max(0,i-2),b=3*Math.min(count,i+2);
            float[] r={c[a+2]-c[b+2],0,c[b]-c[a]};
            rights[i]=dot(r,r)>.01f?unit(r):new float[]{1,0,0};
            double l=dem.height(c[3*i]-rights[i][0]*14,c[3*i+2]-rights[i][2]*14),h=dem.height(c[3*i]+rights[i][0]*14,c[3*i+2]+rights[i][2]*14);
            bank[i]=Double.isNaN(l) || Double.isNaN(h) || dem.alone!=null?0:(float)Math.max(-.16,Math.min(.16,(h-l)/28*.6));
        }
        for(int i=0;i<=count;i++){
            float sum=0;
            int n=0;
            for(int j=Math.max(0,i-9);j<=Math.min(count,i+9);j++,n++)sum+=bank[j];
            frames[i]=new Frame(new float[]{c[3*i],c[3*i+1],c[3*i+2]},new float[]{rights[i][0],sum/n,rights[i][2]});
        }
        centers=c;
        this.rights=new float[3*count+3];
        for(int i=0;i<=count;i++)System.arraycopy(frames[i].right,0,this.rights,3*i,3);
        List<Frame> all=new ArrayList<>(Arrays.asList(extend(frames[0],frames[Math.min(4,count)])));
        Collections.reverse(all);
        all.addAll(Arrays.asList(frames));
        all.addAll(Arrays.asList(extend(frames[count],frames[Math.max(0,count-4)])));
        full=all.toArray(new Frame[0]);

        int samples=Math.min(480,Math.max(2,(int)Math.ceil(course.length/14)));
        exposure=new float[2*samples+2];
        IntStream.rangeClosed(0,samples).parallel().forEach(i->{
            int p=3*(int)Math.round((double)i*count/samples);
            if(dem.alone!=null){exposure[2*i]=exposure[2*i+1]=1;return;}
            exposure[2*i]=dem.visibility(Relief.MORNING,c[p],c[p+1],c[p+2],base);
            exposure[2*i+1]=dem.visibility(Relief.EVENING,c[p],c[p+1],c[p+2],base);
        });
        check();
        Map<Long,List<Integer>> hash=new HashMap<>();
        for(int i=0;i<full.length;i++)for(int dx=-2;dx<=2;dx++)for(int dz=-2;dz<=2;dz++)
            hash.computeIfAbsent(cell(full[i].center[0],full[i].center[2],dx,dz),k->new ArrayList<>()).add(i);
        hash.forEach((k,list)->road.put(k,list.stream().mapToInt(Integer::intValue).toArray()));
        float[] low={Float.POSITIVE_INFINITY,0,Float.POSITIVE_INFINITY},high={Float.NEGATIVE_INFINITY,0,Float.NEGATIVE_INFINITY};
        for(int i=0;i<c.length;i+=3)for(int k=0;k<3;k+=2){low[k]=Math.min(low[k],c[i+k]);high[k]=Math.max(high[k],c[i+k]);}
        List<float[]> houses=houses(lifts,low,high);
        boolean built=!houses.isEmpty();
        int close=land(houses);
        piste();
        marks();
        check();
        Resort resort=new Resort(this);
        List<float[]> starts=resort.install(lifts,v(low[0]-500,0,low[2]-500),v(high[0]+500,0,high[2]+500));
        Frame end=frames[count];
        int stations=0;
        for(float[] p:starts)if(Math.hypot(p[0]-end.center[0],p[2]-end.center[2])<260)stations++;
        // Les vrais bâtiments disent si l'arrivée est au village.
        place=close>=5 || stations>=2?Resort.Place.FRONT:stations==1?Resort.Place.LIFT:Resort.Place.WILD;
        List<Frame> runout=new ArrayList<>(),approach=new ArrayList<>();
        if(full.length>frames.length){runout.add(end);runout.addAll(Arrays.asList(full).subList(full.length-12,full.length));}
        approach.addAll(Arrays.asList(frames).subList(frames.length-Math.min(frames.length,10),frames.length-1));
        resort.finish(place,end,runout,approach,starts,built || dem.surveyed(end.center[0],end.center[2]));
    }

    private static float chance(int x,int z,int salt){
        int h=x*73856093^z*19349663^salt*83492791;
        h=(h^(h>>>13))*1274126177;
        return ((h^(h>>>16))&65535)/65536f;
    }
    /** Demi-côté de la grille moyenne d'un secteur, avant le panorama. */
    static final float REACH=700;
    /** Secteur du mode dameuse : aucun tracé de course, toutes les pistes à leur place.
     *  `obstacles` reçoit la position et le rayon des arbres, des pylônes et des bâtiments. */
    Scenery(Groom.Ground ground,float cx,float cz,float base,List<Resort.Lift> lifts,List<float[]> obstacles)throws InterruptedException{
        this.ground=ground;this.base=base;course=null;dem=ground.dem;length=1;
        boolean powder=ground.scene==Groom.Scene.POWDER;
        snow=powder?.5f:.38f;
        rock=rock(dem.latitude,dem.longitude);
        frames=full=new Frame[0];
        centers=new float[]{cx,0,cz,cx,0,cz-1};rights=new float[]{1,0,0,1,0,0};
        Groom.Plan plan=ground.plan;
        float eye=rise(plan.nearest(cx,cz),cx,cz),morning=dem.visibility(Relief.MORNING,cx,eye,cz,base),evening=dem.visibility(Relief.EVENING,cx,eye,cz,base);
        exposure=new float[]{morning,evening,morning,evening};
        lowland=(float)(Math.min(900,eye+base-500)*Math.max(0,Math.min(1,(58-dem.latitude)/8))-base);

        // Grille de 10 m, calée sur le monde pour que les secteurs se superposent.
        float step=10;
        int n=(int)(REACH/step),count=2*n+1,i0=Math.round(cx/step)-n,j0=Math.round(cz/step)-n;
        float[][] y=new float[count][count];
        float[][][] soil=new float[count][count][],normals=new float[count][count][3];
        for(int j=0;j<count;j++){
            check();
            for(int i=0;i<count;i++){
                float x=(i0+i)*step,z=(j0+j)*step;
                Groom.Near near=plan.nearest(x,z);
                y[j][i]=rise(near,x,z);
                float[] land=dem.land(x,z);
                if(land==null)land=new float[4];
                int known=dem.cover(x,z);
                if(known>=0)land[0]=known;
                if(near!=null){float half=plan.runs[near.run].half,k=smooth(half+2,half+18,near.distance);for(int c=0;c<4;c++)land[c]*=k;}
                soil[j][i]=land;
            }
        }
        for(int j=1;j<count;j++)for(int i=1;i<count;i++){
            float a=y[j-1][i-1],b=y[j-1][i],e=y[j][i-1],p=y[j][i];
            float[] f=unit(new float[]{-(p-e)/step,1,-(e-a)/step}),m=unit(new float[]{-(b-a)/step,1,-(p-b)/step});
            for(int k=0;k<3;k++){normals[j-1][i-1][k]+=f[k]+m[k];normals[j][i][k]+=f[k]+m[k];normals[j][i-1][k]+=f[k];normals[j-1][i][k]+=m[k];}
        }
        int block=47;
        for(int a=0;a<count-1;a+=block)for(int b=0;b<count-1;b+=block){
            Mesh m=mesh("terrain"+a/block+"_"+b/block);
            int j1=Math.min(count-1,a+block),i1=Math.min(count-1,b+block),w=i1-b+1;
            for(int j=a;j<=j1;j++)for(int i=b;i<=i1;i++){
                float[] f=unit(normals[j][i]);
                int k=m.add((i0+i)*step,y[j][i],(j0+j)*step,f[0],f[1],f[2]);
                m.soil(k,soil[j][i],bare(y[j][i]));
                if(i>b && j>a){m.face(k-w-1,k,k-1);m.face(k-w-1,k-w,k);}
            }
        }
        float x0=i0*step,z0=j0*step,x1=(i0+count-1)*step,z1=(j0+count-1)*step;
        panorama(x0,x1,z0,z1);
        check();

        // Vrais sapins, serrés près de l'engin et clairsemés plus loin.
        for(int ring=0;ring<2;ring++){
            float cell=ring==0?11:26,inside=ring==0?0:390,outside=ring==0?390:690;
            Map<Long,List<float[]>> squares=new TreeMap<>();
            for(int k=Math.round((cx-outside)/cell);k<=Math.round((cx+outside)/cell);k++)for(int l=Math.round((cz-outside)/cell);l<=Math.round((cz+outside)/cell);l++){
                float x=(k+chance(k,l,1)*.8f)*cell,z=(l+chance(k,l,2)*.8f)*cell,away=Math.max(Math.abs(x-cx),Math.abs(z-cz));
                if(!(away>=inside && away<outside))continue;
                int known=dem.cover(x,z);
                float[] land=known<0?dem.land(x,z):null;
                if(known==0 || known<0 && (land==null || land[0]<=.5f))continue;
                Groom.Near near=plan.nearest(x,z);
                if(near!=null && near.distance<plan.runs[near.run].half+3.5f)continue;
                float h=rise(near,x,z),height=(6+chance(k,l,3)*11)*(.35f+.65f*Math.min(1,Math.max(0,(2150-h-base)/350))),turn=chance(k,l,4)*6;
                if(ring==0)obstacles.add(new float[]{x,z,.5f});
                float cos=(float)Math.cos(turn)*height,sin=(float)Math.sin(turn)*height;
                squares.computeIfAbsent((long)Math.floor(x/250)*100000+(long)Math.floor(z/250),q->new ArrayList<>()).add(new float[]{cos,0,sin,x, 0,height,0,h-.8f, -sin,0,cos,z});
            }
            for(List<float[]> group:squares.values()){
                float[] flat=new float[12*group.size()];
                for(int i=0;i<group.size();i++)System.arraycopy(group.get(i),0,flat,12*i,12);
                (ring==0?near:far).add(flat);
            }
        }
        check();

        // Remontées à leur vraie place. Leurs pylônes se contournent.
        List<float[]> starts=new Resort(this).install(lifts,v(x0,0,z0),v(x1,0,z1));
        for(float[] p:pylons)obstacles.add(new float[]{p[0],p[2],.7f});
        for(float[] p:starts)obstacles.add(new float[]{p[0],p[2],4});
        int built=0;
        next:for(float[] b:dem.buildings(x0,z0,x1,z1)){
            if(++built>900)break;
            float size=Math.max(b[2],b[3])/2;
            for(float[] p:starts)if(Math.hypot(p[0]-b[0],p[2]-b[1])<16)continue next;
            Groom.Near near=plan.nearest(b[0],b[1]);
            if(near!=null && near.distance<plan.runs[near.run].half+Math.min(8,size))continue;
            chalet(v(b[0],rise(near,b[0],b[1]),b[1]),b[2],b[3],b[4],b[5]>0?b[5]:Math.min(8,4+b[3]*.25f),false);
            obstacles.add(new float[]{b[0],b[1],size*.8f});
        }

        // Jalons tous les 40 m, à la couleur de la piste.
        Mesh white=mesh("white");
        for(int r=0;r<plan.runs.length;r++){
            Groom.Run run=plan.runs[r];
            boolean close=false;
            for(int i=0;i<run.x.length && !close;i++)close=Math.max(Math.abs(run.x[i]-cx),Math.abs(run.z[i]-cz))<REACH+400;
            if(!close)continue;
            Mesh color=mesh(run.difficulty.equals("novice")?"markers":run.difficulty.equals("easy")?"blue":run.difficulty.equals("intermediate")?"red":run.difficulty.equals("advanced")?"dark":"orange");
            for(float d=8;d<run.length();d+=40){
                float[] at=run.at(d);
                if(Math.max(Math.abs(at[0]-cx),Math.abs(at[1]-cz))>=600)continue;
                for(int side=-1;side<=1;side+=2){
                    float x=at[0]-at[3]*side*(run.half+1.2f),z=at[1]+at[2]*side*(run.half+1.2f);
                    // Pas de jalon au milieu de la piste voisine.
                    Groom.Near near=plan.nearest(x,z);
                    if(near!=null && (near.distance<plan.runs[near.run].half+.4f || near.run!=r && near.distance<8))continue;
                    float[] foot=v(x,rise(near,x,z)-.5f,z);
                    color.beam(foot,up(foot,2.1),.045f);
                    white.beam(up(foot,2.1),up(foot,2.3),.05f);
                }
            }
        }
    }

    /** Vrais bâtiments, les plus proches de la piste d'abord. La gare est déjà dessinée avec sa remontée. */
    private List<float[]> houses(List<Resort.Lift> lifts,float[] low,float[] high){
        List<float[]> ends=new ArrayList<>(),out=new ArrayList<>();
        for(Resort.Lift l:lifts)if(l.path.length>1){ends.add(local(l.path[0],l.path[1]));ends.add(local(l.path[l.path.length-2],l.path[l.path.length-1]));}
        Map<float[],Float> away=new IdentityHashMap<>();
        next:for(float[] b:dem.buildings(low[0]-1000,low[2]-1000,high[0]+1000,high[2]+1000)){
            for(float[] e:ends)if(Math.hypot(e[0]-b[0],e[2]-b[1])<16)continue next;
            float best=Float.POSITIVE_INFINITY;
            for(int i=0;i<centers.length;i+=36)best=Math.min(best,(centers[i]-b[0])*(centers[i]-b[0])+(centers[i+2]-b[1])*(centers[i+2]-b[1]));
            away.put(b,best);
            out.add(b);
        }
        out.sort(Comparator.comparing(away::get));
        return new ArrayList<>(out.subList(0,Math.min(900,out.size())));
    }

    /** Renvoie le nombre de bâtiments à moins de 260 m de l'arrivée. */
    private int land(List<float[]> houses)throws InterruptedException{
        float minX=Float.POSITIVE_INFINITY,maxX=-minX,minZ=minX,maxZ=-minX;
        for(int i=0;i<centers.length;i+=3){
            minX=Math.min(minX,centers[i]);maxX=Math.max(maxX,centers[i]);
            minZ=Math.min(minZ,centers[i+2]);maxZ=Math.max(maxZ,centers[i+2]);
        }
        float[] xx=ticks(minX,maxX),zz=ticks(minZ,maxZ);
        float span=Math.max(maxX-minX,maxZ-minZ), cell=Math.max(8,span/240);
        float[][] y=new float[zz.length][xx.length],off=new float[zz.length][xx.length];
        float[][][] soil=new float[zz.length][xx.length][];
        IntStream.range(0,zz.length).parallel().forEach(j->{
            if(Thread.currentThread().isInterrupted())return;
            for(int i=0;i<xx.length;i++){
                float[] near=axis(xx[i],zz[j]);
                float d=near==null?100:near[0];
                off[j][i]=d;
                y[j][i]=surface(xx[i],zz[j],near)-Math.max(1.7f,cell*.17f)*(1-smooth(20,31,d));
                float[] land=dem.land(xx[i],zz[j]);
                if(land==null)land=new float[4];
                int known=dem.cover(xx[i],zz[j]);
                if(known>=0)land[0]=known;
                float clear=smooth(22,50,d);
                for(int k=0;k<4;k++)land[k]*=clear;
                soil[j][i]=land;
            }
        });
        check();
        float[][][] normals=new float[zz.length][xx.length][3];
        for(int j=1;j<zz.length;j++)for(int i=1;i<xx.length;i++){
            float w=xx[i]-xx[i-1],h=zz[j]-zz[j-1],a=y[j-1][i-1],b=y[j-1][i],e=y[j][i-1],p=y[j][i];
            // Triangles a,e,p puis a,p,b. Normales unitaires ajoutées à chaque sommet.
            float[] n=unit(new float[]{-(p-e)/w,1,-(e-a)/h}),m=unit(new float[]{-(b-a)/w,1,-(p-b)/h});
            for(int k=0;k<3;k++){
                normals[j-1][i-1][k]+=n[k]+m[k];normals[j][i][k]+=n[k]+m[k];
                normals[j][i-1][k]+=n[k];normals[j-1][i][k]+=m[k];
            }
        }
        // Blocs séparés : seuls ceux du champ de vision sont dessinés.
        int block=48;
        for(int j0=0;j0<zz.length-1;j0+=block)for(int i0=0;i0<xx.length-1;i0+=block){
            Mesh m=mesh("terrain"+j0/block+"_"+i0/block);
            int j1=Math.min(zz.length-1,j0+block),i1=Math.min(xx.length-1,i0+block),w=i1-i0+1;
            for(int j=j0;j<=j1;j++)for(int i=i0;i<=i1;i++){
                float[] n=unit(normals[j][i]);
                int k=m.add(xx[i],y[j][i],zz[j],n[0],n[1],n[2]);
                m.soil(k,soil[j][i],bare(y[j][i]));
                if(i>i0 && j>j0){m.face(k-w-1,k,k-1);m.face(k-w-1,k-w,k);}
            }
        }
        panorama(xx[0],xx[xx.length-1],zz[0],zz[zz.length-1]);
        int close=0;
        Frame end=frames[frames.length-1];
        for(float[] r:houses){
            float x=r[0],z=r[1];
            int i=Arrays.binarySearch(xx,x),j=Arrays.binarySearch(zz,z);
            if(i<0)i=-i-1;
            if(j<0)j=-j-1;
            if(i<1 || j<1 || i>=xx.length || j>=zz.length){
                // Au-delà de la grille fine, posé sur le panorama.
                double h=dem.height(x,z);
                if(!Double.isNaN(h))chalet(new float[]{x,(float)(h-base)-.5f,z},r[2],r[3],r[4],r[5]>0?r[5]:Math.min(8,4+r[3]*.25f),false);
                continue;
            }
            if(Math.hypot(x-end.center[0],z-end.center[2])<260)close++;
            // Aucun mur sur la piste du jeu, plus large que la vraie.
            float[] near=axis(x,z);
            if(near!=null && near[0]<=15+Math.max(r[2],r[3])/2)continue;
            float u=(x-xx[i-1])/(xx[i]-xx[i-1]),t=(z-zz[j-1])/(zz[j]-zz[j-1]),a=y[j-1][i-1],b=y[j-1][i],e=y[j][i-1],p=y[j][i];
            // Hauteur courante d'un chalet quand elle n'est pas connue.
            chalet(new float[]{x,u>t?a+(b-a)*u+(p-b)*t:a+(e-a)*t+(p-e)*u,z},r[2],r[3],r[4],r[5]>0?r[5]:Math.min(8,4+r[3]*.25f),false);
        }
        trees(xx,zz,y,off,cell/Math.max(8,span/280),minX-200,maxX+200,minZ-200,maxZ+200);
        return close;
    }

    private static final float[] BARE=new float[4];
    private float bare(float y){return 1-smooth(lowland-350,lowland,y);}
    /** Montagnes autour de la grille fine, jusqu'à 25 km. Le maillage rayonne depuis la piste :
     *  sa finesse à l'écran reste constante, du versant d'en face à l'horizon. */
    private void panorama(float x0,float x1,float z0,float z1)throws InterruptedException{
        if(dem.alone!=null)return;
        int sectors=768,wedge=64;
        float cx=(x0+x1)/2,cz=(z0+z1)/2,hx=(x1-x0)/2,hz=(z1-z0)/2,far=25000;
        int rings=(int)(Math.log(far/Math.min(hx,hz))/.027),rows=rings+2;
        float[][][] p=new float[rows][sectors][],soil=new float[rows][sectors][],normals=new float[rows][sectors][3];
        IntStream.range(0,rows).parallel().forEach(row->{
            if(Thread.currentThread().isInterrupted())return;
            int k=row-1;
            for(int s=0;s<sectors;s++){
                double angle=s*2*Math.PI/sectors;
                float wx=(float)Math.cos(angle),wz=(float)Math.sin(angle);
                // Bord de la grille fine dans cette direction.
                float edge=Math.min(hx/Math.max(.0001f,Math.abs(wx)),hz/Math.max(.0001f,Math.abs(wz)));
                float range=k<0?edge*.97f:edge*(float)Math.pow(far/edge,(float)k/rings);
                float y=rise(cx+wx*range,cz+wz*range);
                if(Float.isNaN(y))continue;
                // Au loin, garder les crêtes qui passent entre deux anneaux.
                float gap=range*(float)Math.log(far/edge)/rings;
                if(k>0 && gap>60)for(int side=-1;side<=1;side+=2){
                    float h=rise(cx+wx*(range+side*gap/3),cz+wz*(range+side*gap/3));
                    if(h>y)y=h;
                }
                // Le premier anneau passe sous la grille, sans fente au raccord. Puis rondeur de la Terre, réfraction comprise.
                y-=(k<0?12:k==0?.6f:0)+range*range/14600000;
                p[row][s]=new float[]{cx+wx*range,y,cz+wz*range};
                float[] land=dem.land(p[row][s][0],p[row][s][2]);
                soil[row][s]=land==null?BARE:land;
            }
        });
        check();
        for(int row=1;row<rows;row++)for(int s=0;s<sectors;s++){
            int t=(s+1)%sectors;
            float[] a=p[row-1][s],b=p[row-1][t],c=p[row][t],d=p[row][s];
            if(a==null || b==null || c==null || d==null)continue;
            float[] n=up(cross(sub(d,a),sub(c,a))),m=up(cross(sub(c,a),sub(b,a)));
            for(int k=0;k<3;k++){
                normals[row-1][s][k]+=n[k]+m[k];normals[row][t][k]+=n[k]+m[k];
                normals[row][s][k]+=n[k];normals[row-1][t][k]+=m[k];
            }
        }
        for(int from=0;from<sectors;from+=wedge){
            Mesh m=mesh("terrain_horizon"+from/wedge);
            int w=wedge+1;
            for(int row=0;row<rows;row++)for(int i=0;i<w;i++){
                int s=(from+i)%sectors;
                float[] q=p[row][s],n=normals[row][s];
                boolean known=q!=null;
                float l=(float)Math.sqrt(dot(n,n));
                int k=known?l>1e-6f?m.add(q[0],q[1],q[2],n[0]/l,n[1]/l,n[2]/l):m.add(q[0],q[1],q[2],0,1,0):m.add(cx,0,cz,0,1,0);
                m.soil(k,known?soil[row][s]:BARE,known?bare(q[1]):0);
                if(row>0 && i>0 && known && p[row][(from+i-1)%sectors]!=null && p[row-1][s]!=null && p[row-1][(from+i-1)%sectors]!=null){
                    m.face(k-w-1,k-1,k);m.face(k-w-1,k,k-w);
                }
            }
        }
    }
    private float rise(float x,float z){return ground(x,z,Double.NaN);}
    private static float[] up(float[] n){n=unit(n);return n[1]<0?mul(n,-1):n;}
    /** Grands ensembles géologiques : dolomie pâle, calcaire gris clair des Préalpes, du Jura et des Alpes du Nord, roche sombre ailleurs. */
    static float[] rock(double lat,double lon){
        if(in(lat,46,46.95) && in(lon,11.45,12.7) || in(lat,46.05,46.35) && in(lon,10.8,11))return new float[]{.50f,.44f,.40f};
        boolean prealps=in(lat,45.9,46.45) && lon<6.78 || in(lat,45.35,45.9) && lon<6.33 || in(lat,44.55,45.35) && lon<5.78 || in(lat,46.45,48) && lon<7.1;
        boolean north=lat>46.52 && lat<47.2 && in(lon,7.1,9.6) || lat>47.22 && lat<48.2 && in(lon,9.6,16);
        return prealps || north || in(lat,42.5,42.85) && in(lon,-.7,.15)?new float[]{.40f,.40f,.42f}:new float[]{.23f,.27f,.35f};
    }
    private static boolean in(double v,double low,double high){return v>=low && v<=high;}

    private long seed=37;
    private float random(){
        seed=seed*6364136223846793005L+1;
        return (seed>>>40)/16777216f;
    }
    private void trees(float[] xx,float[] zz,float[][] y,float[][] off,float coarse,float x0,float x1,float z0,float z1)throws InterruptedException{
        double line=2130-Math.max(0,course.track[0]-46)*93;
        float chance=Math.min(.92f,.48f*coarse*coarse);
        // Une piste tout entière au-dessus de la forêt n'a aucun sapin.
        boolean bare=true;
        for(double h:course.altitude)if(h<=2050)bare=false;
        // Vraie forêt dense au bord de la piste, éclaircie au loin.
        int groves=0,trees=0;
        for(float z:zz)if(z>z0 && z<z1)for(float x:xx)if(x>x0 && x<x1 && dem.forest(x,z))groves++;
        float thinning=Math.min(1,3000/Math.max(1,groves*chance));
        Map<Long,List<float[]>> close=new TreeMap<>(),distant=new TreeMap<>();
        for(int j=1;j<zz.length;j++){
            check();
            for(int i=1;i<xx.length;i++){
                float w=xx[i]-xx[i-1],h=zz[j]-zz[j-1],d=off[j][i];
                if(d<=22 || w>=26 || h>=26 || w<=3 || h<=3 )continue;
                float x=xx[i],z=zz[j],p=y[j][i],b=y[j-1][i],c=y[j][i-1],cover=bare?0:(float)Math.min(1,Math.max(0,(2150-p-base)/350));
                if(random()>=chance*cover*(d<100?1:thinning))continue;
                int known=dem.cover(x,z);
                if(known==0)continue;
                float[] land=known<0?dem.land(x,z):null;
                if(land!=null){if(trees>=3400 || land[0]<=.5f)continue;}
                else if(known<0){
                    if(!course.profiled && dem.alone==null || trees>=3400 || p+base>=line+65*Math.sin(x*.017) || Math.abs(p-b)>=h*.82 || Math.abs(p-c)>=w*.82)continue;
                    if(Math.sin(.041*x+.013*z)+Math.cos(.019*x-.037*z)+.66*Math.sin(.083*z+.091*x)<=-.19)continue;
                }
                trees++;
                float height=(6+random()*11)*(.35f+.65f*cover),s=random()*.22f,t=random()*.19f;
                float tx=x-w*s,tz=z-h*s-h*t,ty=p+(y[j-1][i-1]-p)*s+(b-p)*t-1.3f;
                float turn=random()*6,cos=(float)Math.cos(turn)*height,sin=(float)Math.sin(turn)*height;
                float[] m={cos,0,sin,tx, 0,height,0,ty, -sin,0,cos,tz};
                (d<80?close:distant).computeIfAbsent((long)Math.floor(tx/250)*100000+(long)Math.floor(tz/250),k->new ArrayList<>()).add(m);
            }
        }
        for(int k=0;k<2;k++)for(List<float[]> group:(k==0?close:distant).values()){
            float[] flat=new float[12*group.size()];
            for(int i=0;i<group.size();i++)System.arraycopy(group.get(i),0,flat,12*i,12);
            (k==0?near:far).add(flat);
        }
    }

    private void strip(Mesh m,int w,boolean flip){
        // Les deux rangées sont déjà ajoutées : relier les sommets voisins.
        int k=m.count-w,a=k-w;
        for(int i=1;i<w;i++){
            int p=a+i-1,q=a+i,r=k+i,s=k+i-1;
            if(flip){m.face(p,q,r);m.face(p,r,s);}else{m.face(p,r,q);m.face(p,s,r);}
        }
    }
    /** Champ de bosses : un point tous les 90 cm environ, pour que chaque bosse ait son volume et son ombre. */
    private void bumpy(Moguls moguls)throws InterruptedException{
        int lead=(full.length-frames.length)/2,strips=24,w=strips+1;
        double spacing=course.length/(frames.length-1);
        int steps=Math.max(1,(int)Math.ceil(spacing/.9)),rows=(full.length-1)*steps+1;
        Mesh whole=new Mesh();
        double[] h=new double[2];
        for(int i=0;i<rows;i++){
            if(i%256==0)check();
            int k=Math.min(full.length-2,i/steps);
            double t=(double)(i-k*steps)/steps,d=(k+t-lead)*spacing,size=Math.min(1,moguls.size(d)*3);
            Frame a=full[k],b=full[k+1];
            Frame f=new Frame(add3(a.center,mul(sub(b.center,a.center),(float)t)),add3(a.right,mul(sub(b.right,a.right),(float)t)));
            for(int s=0;s<w;s++){
                double lane=((double)s/strips*2-1)*1.22;
                moguls.height(d,lane,h);
                float[] p=f.lane(lane);
                whole.add(p[0],p[1]+(float)h[0],p[2],0,1,0);
                whole.uv(h[1],size*(1-Moguls.smooth(7.4,10,Math.abs(lane*9))));
            }
            if(i>0)strip(whole,w,false);
        }
        whole.soften();
        // Découpé en tronçons : seuls ceux du champ de vision sont dessinés.
        int block=200;
        for(int from=0;from<rows-1;from+=block){
            int last=Math.min(rows-1,from+block);
            Mesh m=mesh("groomed"+from/block);
            for(int v=from*w;v<(last+1)*w;v++){
                m.add(whole.points[3*v],whole.points[3*v+1],whole.points[3*v+2],whole.normals[3*v],whole.normals[3*v+1],whole.normals[3*v+2]);
                m.uv(whole.uv[2*v],whole.uv[2*v+1]);
            }
            for(int i=from+1;i<=last;i++)for(int s=1;s<w;s++){
                int r=(i-from)*w+s,q=r-w;
                m.face(q-1,r,q);m.face(q-1,r-1,r);
            }
        }
    }
    private void piste()throws InterruptedException{
        double[] lanes={1.22,1.5,1.85,2.3,2.8,3.3,3.9};
        Mesh shoulder=mesh("shoulder");
        for(int side=-1;side<=1;side+=2){
            float[][] before=null;
            for(Frame f:full){
                float[][] now=new float[lanes.length][];
                for(int i=0;i<lanes.length;i++){
                    float[] p=f.lane(side*lanes[i]);
                    if(i>0){
                        float[] near=axis(p[0],p[2]);
                        p[1]=surface(p[0],p[2],near)-(i==lanes.length-1?.7f:0);
                        // À l'intérieur d'un virage serré, la bande se replie sur la piste : l'enfoncer dessous.
                        if(near!=null && near[0]<lanes[i]*9-.5f)p[1]-=2*Math.max(0,Math.min(1,(13.5f-near[0])/2.5f));
                    }
                    now[i]=p;
                    shoulder.soil(shoulder.add(p[0],p[1],p[2],0,1,0),BARE,0);
                }
                if(before!=null)strip(shoulder,now.length,side<0);
                before=now;
            }
        }
        shoulder.soften();
        if(course.moguls!=null)bumpy(course.moguls);
        Mesh groomed=course.moguls==null?mesh("groomed"):null,edge=mesh("edge"),bank=mesh("bank");
        double v=course.length/(frames.length-1)/5;
        float[][] before=null;
        for(int i=0;i<full.length;i++){
            float[][] now=new float[13][];
            if(groomed!=null)for(int k=-6;k<=6;k++){
                now[k+6]=full[i].lane(k*1.22/6);
                groomed.add(now[k+6][0],now[k+6][1],now[k+6][2],0,1,0);
                groomed.uv(k*1.22/6*9/4,i*v);
            }
            if(groomed!=null && before!=null)strip(groomed,13,false);
            before=now;
            if(i==0)continue;
            Frame a=full[i-1],b=full[i];
            // Pas de bourrelet de dameuse en neige profonde.
            if(!course.powder)for(int side=-1;side<=1;side+=2){
                float[] ca=up(a.lane(side*1.19),.28+.12*Math.sin((i-1)*.63+side)),cb=up(b.lane(side*1.19),.28+.12*Math.sin(i*.63+side));
                float[] inner=a.lane(side*1.08),next=b.lane(side*1.08),oa=a.lane(side*1.22),ob=b.lane(side*1.22);
                if(side>0){edge.quad(inner,ca,cb,next);bank.quad(ca,oa,ob,cb);}
                else{edge.quad(next,cb,ca,inner);bank.quad(cb,ob,oa,ca);}
            }
        }
        if(groomed!=null)groomed.soften();
    }
    private float[] spot(double d,double lane,double lift){return up(frame(d).lane(lane),lift);}

    private void marks(){
        Mesh dye=mesh("dye"),ramps=mesh("ramps"),orange=mesh("orange"),red=mesh("red"),blue=mesh("blue"),nets=mesh("nets");
        Mesh white=mesh("white"),dark=mesh("dark"),markers=mesh("markers");
        Slope.Gate[] gates=course.gates;
        int next=0,dashes=course.event==Slope.Event.FREE || gates.length==0?0:(int)(Math.max(0,gates[gates.length-1].distance-8)/3);
        for(int n=0;n<dashes;n++){
            double from=8+n*3.;
            while(next<gates.length-1 && gates[next].distance<=from)next++;
            float[][] q=new float[4][];
            double[][] at={{from,-.007},{from,.007},{from+1.7,.007},{from+1.7,-.007}};
            for(int k=0;k<4;k++){
                int i=gates[next].distance>at[k][0] || next==gates.length-1?next:next+1;
                double lane=course.line(at[k][0],i,1)+at[k][1];
                q[k]=spot(at[k][0],lane,.03+course.ramp(at[k][0],lane));
            }
            dye.quad(q[0],q[1],q[2],q[3]);
        }
        double half=Slope.RAMP_HALF,step=Slope.RAMP/10;
        for(Slope.Gate g:gates)if(g.ramp()){
            for(int i=0;i<10;i++){
                double a=i*step,b=a+step,ha=Slope.rampHeight(a),hb=Slope.rampHeight(b);
                ramps.quad(spot(g.jump+a,g.offset-half,ha),spot(g.jump+a,g.offset+half,ha),spot(g.jump+b,g.offset+half,hb),spot(g.jump+b,g.offset-half,hb));
                for(int side=-1;side<=1;side+=2){
                    double out=g.offset+side*(half+.035),x=g.offset+side*half,in=g.offset+side*(half-.014);
                    ramps.quad(spot(g.jump+a,out,-.1),spot(g.jump+a,x,ha),spot(g.jump+b,x,hb),spot(g.jump+b,out,-.1));
                    if(!course.powder)dye.quad(spot(g.jump+a,x,ha+.02),spot(g.jump+a,in,ha+.02),spot(g.jump+b,in,hb+.02),spot(g.jump+b,x,hb+.02));
                }
            }
            double lip=g.jump+Slope.RAMP;
            ramps.quad(spot(lip,g.offset-half,.9),spot(lip,g.offset+half,.9),spot(lip,g.offset+half,-.1),spot(lip,g.offset-half,-.1));
            // Une bosse naturelle n'a ni traits bleus ni jalons.
            if(course.powder)continue;
            for(int k=0;k<2;k++){
                double a=Slope.RAMP-.35-k*.9,b=a+.3,ha=Slope.rampHeight(a)+.022,hb=Slope.rampHeight(b)+.022;
                dye.quad(spot(g.jump+a,g.offset-half,ha),spot(g.jump+a,g.offset+half,ha),spot(g.jump+b,g.offset+half,hb),spot(g.jump+b,g.offset-half,hb));
            }
            for(int side=-1;side<=1;side+=2){
                float[] foot=spot(lip,g.offset+side*(half+.03),.9);
                orange.beam(up(foot,-.9),up(foot,.75),.03f);
            }
        }
        // Cassures naturelles, soulignées en travers comme le font les traceurs.
        if(course.snow==Slope.Snow.GROOMED)for(Slope.Bump bump:course.bumps){
            for(double back:new double[]{.4,1.3})for(int k=-6;k<6;k++){
                double x=k*.14,d=bump.distance-back;
                dye.quad(spot(d,x,.03),spot(d,x+.14,.03),spot(d+.35,x+.14,.03),spot(d+.35,x,.03));
            }
            for(int side=-1;side<=1;side+=2){float[] foot=spot(bump.distance,side*.88,0);orange.beam(foot,up(foot,1.3),.04f);}
        }
        if(!course.powder)for(int i=3;i<frames.length-4;i+=2){
            float[] ahead=sub(frames[i+3].center,frames[i-3].center);
            double fall=-ahead[1]/Math.max(.1,Math.hypot(ahead[0],ahead[2])),bend=cross(frames[i-3].right,frames[i+3].right)[1];
            for(int side=-1;side<=1;side+=2)if(fall>.42 || Math.abs(bend)>.16 && side*bend>0){
                float[] p=up(frames[i-1].lane(side*1.19),.1),q=up(frames[i+1].lane(side*1.19),.1),d=sub(q,p);
                double w=Math.sqrt(dot(d,d));
                if(w<.05)continue;
                nets.quad(p,q,up(q,1.75),up(p,1.75));
                // Ordre des sommets après inversion : a, c, b puis a, d, c.
                double[][] uv={{0,1.75},{w,0},{w,1.75},{0,1.75},{0,0},{w,0}};
                for(double[] k:uv)nets.uv(k[0],k[1]);
                red.beam(up(p,-.3),up(p,1.85),.022f);
            }
        }
        for(int n=0;n<Math.ceil(course.length/20);n++)for(int side=-1;side<=1;side+=2){
            float[] foot=frame(n*20).lane(side*1.105);
            double h=side>0 && n%5==0?2.65:2.05;
            markers.beam(foot,up(foot,h),.055f);
            if(side>0)orange.beam(up(foot,h),up(foot,h+.38),.057f);
        }
        for(int i=0;i<gates.length;i++){
            Slope.Gate g=gates[i];
            if(g.open)continue;
            Frame f=frame(g.distance);
            Mesh color=i%2==0?red:blue;
            for(int side=-1;side<=1;side+=2){
                float[] foot=f.lane(g.offset+side*g.half),flag=mul(f.right,(float)(side*Slope.PANEL));
                if(course.event==Slope.Event.SLALOM){
                    color.beam(foot,up(foot,1.85),.032f);
                    white.beam(up(foot,1.5),up(foot,1.58),.036f);
                    continue;
                }
                float[] wind=cross(UP,f.right),last=null;
                for(float[] p:new float[][]{foot,add3(foot,flag)}){color.beam(p,up(p,1.83),.035f);white.beam(up(p,.72),up(p,.83),.039f);}
                for(int k=0;k<=8;k++){
                    float t=k/8f;
                    double bow=Math.sin(t*Math.PI);
                    float[] p=up(add3(add3(foot,mul(flag,t)),mul(wind,(float)(bow*(.092+.026*Math.sin(14*t))))),-bow*.025);
                    if(last!=null){
                        white.quad(up(last,1.59),up(p,1.59),up(p,1.645),up(last,1.645));
                        color.quad(up(last,1.59),up(p,1.59),up(p,1),up(last,1));
                    }
                    last=p;
                }
            }
        }
    }

    void chalet(float[] ground,float sx,float sz,float angle,float height,boolean detailed){
        Mesh timber=mesh("timber"),roofs=mesh("roofs"),windows=mesh("windows"),eaves=mesh("eaves");
        float[] x=mul(v(Math.cos(angle),0,Math.sin(angle)),sx/2),z=mul(v(-Math.sin(angle),0,Math.cos(angle)),sz/2);
        float[] eave=up(ground,Math.max(3,height)),peak=up(eave,Math.min(4,sz*.25));
        boolean close=detailed || Math.sqrt(dot(ground,ground))<2800;
        if(close){
            float[] chimney=add3(add3(peak,mul(x,.46f)),mul(z,.27f));
            timber.beam(up(chimney,-2),up(chimney,.75),.39f);
            roofs.beam(up(chimney,.75),up(chimney,.93),.49f);
        }
        for(int sign=-1;sign<=1;sign+=2){
            float[] a=add3(eave,mul(add3(x,z),sign)),b=add3(eave,mul(sub(x,z),sign)),c=sub(eave,mul(add3(x,z),sign));
            float drop=-(height+8);
            timber.quad(a,b,up(b,drop),up(a,drop));
            timber.quad(b,c,up(c,drop),up(b,drop));
            timber.triangle(a,add3(peak,mul(x,sign)),b);
            float[] over=up(mul(z,sign*1.12f),-.18),gable=mul(x,sign*1.09f);
            float[] p=add3(add3(eave,gable),over),q=add3(sub(eave,gable),over);
            roofs.quad(p,add3(peak,gable),sub(peak,gable),q);
            eaves.quad(p,q,up(q,-.36),up(p,-.36));
            if(close)for(int j=-1;j<=1;j++){
                float[] m=up(add3(add3(eave,mul(z,sign*1.012f)),mul(x,j*.54f)),-1.65),w=mul(x,(float)Math.min(.13,.78/Math.sqrt(dot(x,x))));
                windows.quad(sub(m,w),add3(m,w),up(add3(m,w),-1.42),up(sub(m,w),-1.42));
            }
        }
    }
}
