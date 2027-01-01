package fr.jgrosjean.skiomigo;

import java.io.*;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;

/** Mode dameuse, sans aucun dessin : pistes du domaine, neige, engin et surface travaillée.
 *  Portage de Groomer.swift. Mètres locaux : X vers l'est, Z vers le sud. */
final class Groom {
    private Groom(){}
    /** Domaine sous la poudreuse, ou creusé de bosses en fin de journée. */
    enum Scene {
        POWDER, BUMPS;
        static Scene of(String id){return "bumps".equals(id)?BUMPS:POWDER;}
    }
    static float smooth(float a,float b,float x){float t=Math.max(0,Math.min(1,(x-a)/(b-a)));return t*t*(3-2*t);}
    private static float floor(float v){return (float)Math.floor(v);}
    static float sin(float v){return (float)Math.sin(v);}
    static float cos(float v){return (float)Math.cos(v);}
    static float length(float x,float z){return (float)Math.sqrt(x*x+z*z);}
    private static float clamp(float low,float high,float v){return Math.max(low,Math.min(high,v));}
    static long key(int x,int z){return ((long)x<<32)|(z&0xffffffffL);}
    static int keyX(long k){return (int)(k>>32);}
    static int keyZ(long k){return (int)k;}

    static final class Run {
        final String name,difficulty;
        /** Demi-largeur à damer. */
        final float half;
        final float[] x,z,marks;
        Run(String name,String difficulty,float[] x,float[] z,float[] marks){
            this.name=name;this.difficulty=difficulty;this.x=x;this.z=z;this.marks=marks;
            // Trois ou quatre passages suffisent, un peu moins que la vraie largeur.
            half=difficulty.equals("novice") || difficulty.equals("easy")?11:difficulty.equals("intermediate")?10:difficulty.equals("advanced")?8.5f:6;
        }
        float length(){return marks[marks.length-1];}
        /** Cases de 4 m de long sur 2 m de large. */
        int rows(){return Math.max(1,(int)Math.ceil(length()/4));}
        int columns(){return (int)half;}
        int cells(){return rows()*columns();}
        /** x, z, puis direction. */
        float[] at(float d){
            int low=0,high=marks.length-1;
            while(high-low>1){int m=(low+high)/2;if(marks[m]<=d)low=m;else high=m;}
            float gx=x[high]-x[low],gz=z[high]-z[low],t=clamp(0,1,(d-marks[low])/Math.max(.01f,marks[high]-marks[low])),l=Groom.length(gx,gz);
            return new float[]{x[low]+gx*t,z[low]+gz*t,gx/l,gz/l};
        }
    }
    static final class Near {
        int run;
        /** Le long de la ligne, puis en travers, droite positive. */
        float along,side,x,z,distance;
    }

    /** Toutes les pistes du domaine, pour savoir laquelle est sous l'engin. */
    static final class Plan {
        static final float CELL=40;
        final double latitude,longitude,scale;
        final Run[] runs;
        float lowX=Float.POSITIVE_INFINITY,lowZ=lowX,highX=-lowX,highZ=-lowX;
        private final Map<Long,int[]> grid=new HashMap<>();
        static String level(String d){
            return d==null?"other":d.equals("expert")?"advanced":d.equals("novice") || d.equals("easy") || d.equals("intermediate") || d.equals("advanced")?d:"other";
        }
        /** Noms, couleurs et tracés (latitude, longitude à la suite) du plan. Nul si rien ne se dame. */
        static Plan of(List<String> names,List<String> colors,List<double[]> lines){
            int first=-1;
            for(int i=0;i<lines.size();i++)if(lines.get(i).length>3 && (first<0 || lines.get(i).length>lines.get(first).length))first=i;
            if(first<0)return null;
            Plan plan=new Plan(lines.get(first)[0],lines.get(first)[1],names,colors,lines);
            return plan.runs.length==0?null:plan;
        }
        private Plan(double latitude,double longitude,List<String> names,List<String> colors,List<double[]> lines){
            this.latitude=latitude;this.longitude=longitude;scale=111320*Math.cos(latitude*Math.PI/180);
            List<Run> list=new ArrayList<>();
            for(int i=0;i<lines.size();i++){
                double[] c=lines.get(i);
                if(c.length<=3)continue;
                float[] x=new float[c.length/2],z=new float[x.length],marks=new float[x.length];
                int n=0;
                for(int k=0;k+1<c.length;k+=2){
                    float px=(float)((c[k+1]-longitude)*scale),pz=(float)((latitude-c[k])*110540);
                    if(n>0){
                        float d=length(px-x[n-1],pz-z[n-1]);
                        if(!(d>.5f))continue;
                        marks[n]=marks[n-1]+d;
                    }
                    x[n]=px;z[n++]=pz;
                }
                if(n<2)continue;
                // Une surface fermée n'a pas d'axe : suivre son contour ferait tourner en rond.
                if(length(x[0]-x[n-1],z[0]-z[n-1])<2)continue;
                list.add(new Run(names.get(i).trim(),level(colors.get(i)),Arrays.copyOf(x,n),Arrays.copyOf(z,n),Arrays.copyOf(marks,n)));
            }
            runs=list.toArray(new Run[0]);
            Map<Long,List<Integer>> cells=new HashMap<>();
            for(int r=0;r<runs.length;r++){
                Run run=runs[r];
                for(int i=1;i<run.x.length;i++){
                    float ax=run.x[i-1],az=run.z[i-1],bx=run.x[i],bz=run.z[i];
                    lowX=Math.min(lowX,Math.min(ax,bx));highX=Math.max(highX,Math.max(ax,bx));
                    lowZ=Math.min(lowZ,Math.min(az,bz));highZ=Math.max(highZ,Math.max(az,bz));
                    // Chaque segment est rangé dans les mailles à moins de 40 m de lui.
                    int x0=cell(Math.min(ax,bx)-CELL),x1=cell(Math.max(ax,bx)+CELL),z0=cell(Math.min(az,bz)-CELL),z1=cell(Math.max(az,bz)+CELL);
                    float[] out=new float[4];
                    for(int x=x0;x<=x1;x++)for(int z=z0;z<=z1;z++){
                        project((x+.5f)*CELL,(z+.5f)*CELL,ax,az,bx,bz,out);
                        if(out[3]<CELL*1.75f){List<Integer> l=cells.computeIfAbsent(key(x,z),k->new ArrayList<>());l.add(r);l.add(i);}
                    }
                }
            }
            cells.forEach((k,l)->grid.put(k,l.stream().mapToInt(Integer::intValue).toArray()));
        }
        private static int cell(float v){return (int)Math.floor(v/CELL);}
        /** t, x, z, distance. */
        private static void project(float px,float pz,float ax,float az,float bx,float bz,float[] out){
            float wx=bx-ax,wz=bz-az,t=clamp(0,1,((px-ax)*wx+(pz-az)*wz)/Math.max(.0001f,wx*wx+wz*wz));
            out[0]=t;out[1]=ax+wx*t;out[2]=az+wz*t;out[3]=length(out[1]-px,out[2]-pz);
        }
        /** Piste la plus proche à moins de 40 m, en comptant sa largeur : au milieu d'une large bleue,
         *  la noire voisine ne prend pas la place. */
        Near nearest(float px,float pz){
            int[] list=grid.get(key(cell(px),cell(pz)));
            if(list==null)return null;
            int found=-1,segment=0;
            float score=Float.POSITIVE_INFINITY,t=0,x=0,z=0,d=0;
            float[] out=new float[4];
            for(int k=0;k<list.length;k+=2){
                Run run=runs[list[k]];
                int i=list[k+1];
                project(px,pz,run.x[i-1],run.z[i-1],run.x[i],run.z[i],out);
                if(!(out[3]<CELL && out[3]-run.half*.25f<score))continue;
                score=out[3]-run.half*.25f;
                found=list[k];segment=i;t=out[0];x=out[1];z=out[2];d=out[3];
            }
            if(found<0)return null;
            Run run=runs[found];
            float wx=run.x[segment]-run.x[segment-1],wz=run.z[segment]-run.z[segment-1],l=length(wx,wz);
            Near n=new Near();
            n.run=found;n.along=run.marks[segment-1]+t*l;n.side=(px-x)*(-wz/l)+(pz-z)*(wx/l);n.x=x;n.z=z;n.distance=d;
            return n;
        }
    }

    /** Neige travaillée, à un mètre près. 0 : intacte. 255 : parfaitement damée. */
    static final class Field {
        static final int SIDE=32;
        /** Lu par le fil qui dessine les carreaux pendant que l'engin travaille. */
        final Map<Long,byte[]> tiles=new ConcurrentHashMap<>();
        float at(int x,int z){byte[] t=tiles.get(key(x>>5,z>>5));return t==null?0:(t[(z&31)*32+(x&31)]&255)/255f;}
        float value(float px,float pz){
            float x=floor(px),z=floor(pz),t=px-x,s=pz-z;
            int i=(int)x,j=(int)z;
            return (at(i,j)*(1-t)+at(i+1,j)*t)*(1-s)+(at(i,j+1)*(1-t)+at(i+1,j+1)*t)*s;
        }
        /** Passage de la fraise sur un pas d'avancée. Ajoute les carreaux modifiés à `touched`. */
        void stamp(float cx,float cz,float hx,float hz,float half,float depth,float quality,Set<Long> touched){
            float rx=-hz,rz=hx,ex=Math.abs(rx)*half+Math.abs(hx)*depth,ez=Math.abs(rz)*half+Math.abs(hz)*depth;
            for(int x=(int)floor(cx-ex);x<=(int)Math.ceil(cx+ex);x++)for(int z=(int)floor(cz-ez);z<=(int)Math.ceil(cz+ez);z++){
                float ox=x-cx,oz=z-cz;
                if(Math.abs(ox*rx+oz*rz)>half || Math.abs(ox*hx+oz*hz)>depth)continue;
                long key=key(x>>5,z>>5);
                int i=(z&31)*32+(x&31);
                byte[] tile=tiles.computeIfAbsent(key,k->new byte[1024]);
                int was=tile[i]&255,now=(int)Math.min(255,Math.max(was/255f,quality)*255);
                if(now>was){tile[i]=(byte)now;if(touched!=null)touched.add(key);}
            }
        }
    }

    /** Sol et neige. Une instance par fil : elle garde ses altitudes en mémoire. */
    static final class Ground {
        /** Pas des altitudes lues, puis lissées par une courbe sans cassure. */
        static final float PITCH=10,PACKED=.06f;
        final Plan plan;
        final Scene scene;
        final Relief dem;
        private final Map<Long,float[]> lattice=new HashMap<>();
        Ground(Plan plan,Scene scene,Relief.Atlas atlas){this.plan=plan;this.scene=scene;dem=new Relief(atlas,plan.latitude,plan.longitude);}
        private float node(int i,int j){
            long key=key(i>>4,j>>4);
            float[] tile=lattice.get(key);
            if(tile==null){
                tile=new float[256];
                for(int k=0;k<256;k++){
                    double h=dem.height(((i>>4)*16+(k&15))*(double)PITCH,((j>>4)*16+(k>>4))*(double)PITCH);
                    tile[k]=Double.isNaN(h)?0:(float)h;
                }
                if(lattice.size()>3000)lattice.clear();
                lattice.put(key,tile);
            }
            return tile[(j&15)*16+(i&15)];
        }
        private static float weight(int k,float t){
            float u=1-t;
            return (k==0?u*u*u:k==1?3*t*t*t-6*t*t+4:k==2?-3*t*t*t+3*t*t+3*t+1:t*t*t)/6;
        }
        /** Altitude réelle du versant, en mètres. Spline cubique : pente continue. */
        float natural(float px,float pz){
            float qx=px/PITCH,qz=pz/PITCH,x=floor(qx),z=floor(qz),sum=0;
            int i=(int)x,j=(int)z;
            float a=weight(0,qx-x),b=weight(1,qx-x),c=weight(2,qx-x),d=weight(3,qx-x);
            for(int k=0;k<4;k++)sum+=(a*node(i-1,j+k-1)+b*node(i,j+k-1)+c*node(i+1,j+k-1)+d*node(i+2,j+k-1))*weight(k,qz-z);
            return sum;
        }
        /** Sol sous la neige. Une piste est terrassée : son dévers est adouci, sa pente reste la vraie. */
        float bench(float px,float pz,Near near){
            float y=natural(px,pz);
            if(near==null)return y;
            float half=plan.runs[near.run].half,w=1-smooth(half,half+14,near.distance);
            if(!(w>0))return y;
            float middle=natural(near.x,near.z),flat=middle+(y-middle)*.5f;
            return y+(flat-y)*w;
        }
        private static float hash(float x,float z){
            int h=(int)x*374761393+(int)z*668265263;
            h=(h^(h>>>13))*1274126177;
            return ((h^(h>>>16))&65535)/32767.5f-1;
        }
        /** Hasard stable et continu, entre -1 et 1. */
        static float noise(float px,float pz){
            float i=floor(px),j=floor(pz),f=px-i,g=pz-j,u=f*f*(3-2*f),v=g*g*(3-2*g);
            float a=hash(i,j),b=hash(i+1,j),c=hash(i,j+1),d=hash(i+1,j+1);
            return (a+(b-a)*u)*(1-v)+(c+(d-c)*u)*v;
        }
        /** Épaisseur de neige intacte au-dessus du sol. */
        float raw(float x,float z,Near near){
            if(scene==Scene.POWDER)return .55f+.1f*noise(x/23,z/23)+.05f*noise(x/6.5f,z/6.5f);
            float base=.36f+.05f*noise(x/17,z/17);
            if(near==null)return base;
            Run run=plan.runs[near.run];
            float edge=1-smooth(run.half-3,run.half+1,near.distance);
            if(!(edge>0))return base;
            // Les bosses grossissent avec la pente et vers le milieu de la piste.
            float[] at=run.at(near.along);
            float fall=Math.abs(natural(near.x+at[2]*12,near.z+at[3]*12)-natural(near.x-at[2]*12,near.z-at[3]*12))/24;
            float size=(.48f+.55f*smooth(.1f,.42f,fall))*(.75f+.25f*noise(x/31,z/31));
            // Rangées en quinconce, déformées : aucune ligne droite.
            float u=near.along/5.4f+.34f*noise(x/7,z/7),v=near.side/4.3f+.34f*noise(x/8+40,z/8+40);
            float crest=.5f+.5f*cos(2*(float)Math.PI*u)*cos(2*(float)Math.PI*v);
            return base+edge*(size*(crest*crest*(1.6f-.6f*crest)-.35f)+.05f*noise(x/1.7f,z/1.7f));
        }
        /** Surface visible, neige comprise. */
        float surface(float x,float z,Field field){
            Near near=plan.nearest(x,z);
            float done=field.value(x,z),floor=bench(x,z,near);
            return floor+(done>=.999f?PACKED:raw(x,z,near)*(1-done)+PACKED*done);
        }
    }

    /** Engin de damage : lame devant, fraise et peigne derrière. */
    static final class Machine {
        /** Largeur, distance de l'axe à la fraise, et vitesse au-delà de laquelle la neige reste grossière. */
        static final float WIDTH=5.6f,TAIL=4.5f,BEST=5;
        float x,z;
        /** Cap en radians : 0 vers le nord, positif vers l'est. */
        float heading,speed;
        /** Levier, de -1 (recul) à 1 (plein avant), et direction de -1 à 1. */
        float lever,steer;
        boolean tiller=true;
        float turning;
        /** Pente dans l'axe, positive en montée, et dévers, positif à droite en bas. */
        float grade,cross;
        boolean slipping,hit;
        Machine(float x,float z,float heading){this.x=x;this.z=z;this.heading=heading;}
        float wayX(){return sin(heading);}
        float wayZ(){return -cos(heading);}
        boolean working(){return tiller && speed>.25f;}
        /** Qualité du damage à cette vitesse, de 0 à 1. */
        float quality(){return Math.max(.35f,Math.min(1,1-(speed-BEST)*.22f));}
        /** Vitesse permise par la pente, en m/s. La chenille peine en montée. */
        static float limit(float grade,float lever,boolean tiller){
            if(lever<0)return lever*2.6f*Math.max(.35f,1-Math.max(0,-grade)*1.1f);
            return lever*(tiller?6.8f:9)*Math.max(.16f,1-Math.max(0,grade)*1.25f);
        }
        /** `obstacles` : x, z, rayon à la suite. */
        void update(float wanted,Ground ground,float[] obstacles){
            float dt=Math.min(.05f,Math.max(0,wanted));
            if(!(dt>0))return;
            hit=false;
            float wx=wayX(),wz=wayZ(),rx=cos(heading),rz=sin(heading);
            grade=(ground.natural(x+wx*3,z+wz*3)-ground.natural(x-wx*3,z-wz*3))/6;
            cross=(ground.natural(x-rx*2.5f,z-rz*2.5f)-ground.natural(x+rx*2.5f,z+rz*2.5f))/5;
            // Au-delà de 75 % en montée, l'engin n'avance plus sans treuil.
            slipping=lever>0 && grade>.75f || lever<0 && grade<-.75f;
            float goal=slipping?0:limit(grade,lever,tiller),pull=Math.abs(goal)<Math.abs(speed) || goal*speed<0?3.2f:1.7f;
            speed+=clamp(-pull*dt,pull*dt,goal-speed);
            // Les deux chenilles en sens inverse font pivoter sur place.
            float rate=steer*(tiller && speed>1?.46f:.62f);
            turning+=(rate-turning)*(1-(float)Math.exp(-6*dt));
            heading+=turning*dt*(speed<-.1f?-1:1);
            if(heading>(float)Math.PI)heading-=2*(float)Math.PI;else if(heading<-(float)Math.PI)heading+=2*(float)Math.PI;
            wx=wayX();wz=wayZ();
            float nx=x+wx*speed*dt,nz=z+wz*speed*dt;
            // Un fort dévers fait glisser l'engin de côté.
            float drift=Math.max(0,Math.abs(cross)-.45f)*2.4f;
            if(drift>0){nx+=cos(heading)*Math.copySign(drift,cross)*dt;nz+=sin(heading)*Math.copySign(drift,cross)*dt;}
            for(int i=0;i+2<obstacles.length;i+=3){
                float ax=nx-obstacles[i],az=nz-obstacles[i+1],d=length(ax,az),room=obstacles[i+2]+2.6f;
                if(d<room && d>.01f){nx=obstacles[i]+ax/d*room;nz=obstacles[i+1]+az/d*room;if(Math.abs(speed)>1)hit=true;speed*=.3f;}
            }
            Plan p=ground.plan;
            x=clamp(p.lowX-400,p.highX+400,nx);z=clamp(p.lowZ-400,p.highZ+400,nz);
        }
    }

    /** Repère laissé par la fraise. `joined` : suite du passage précédent. */
    static final class Mark {
        final float x,z,heading,quality;
        final boolean joined;
        Mark(float x,float z,float heading,float quality,boolean joined){this.x=x;this.z=z;this.heading=heading;this.quality=quality;this.joined=joined;}
    }

    /** Partie en cours : engin, neige travaillée, trace et avancement. */
    static final class Shift {
        static final float STEP=.5f,MARK=1.5f,NEEDED=.6f;
        /** Neige tassée au-delà de la fraise : le bord du velours reste net. */
        private static final float SPILL=.75f;
        static final float[] FREE={};
        final Scene scene;
        Machine machine;
        final Field field=new Field();
        final ArrayList<Mark> marks=new ArrayList<>();
        /** Cases damées de chaque piste. */
        final BitSet[] cells;
        /** Surface passée en m², recouvrements compris, distance et durée. */
        double swept,travelled,elapsed;
        private boolean pending;
        private float odometer;
        /** Carreaux à redessiner. */
        Set<Long> dirty=new HashSet<>();
        private final Plan plan;
        Shift(Scene scene,Plan plan,Machine machine){
            this.scene=scene;this.plan=plan;this.machine=machine;
            cells=new BitSet[plan.runs.length];
            for(int i=0;i<cells.length;i++)cells[i]=new BitSet();
        }
        void update(double dt,Ground ground,float[] obstacles){
            double left=Math.min(.25,Math.max(0,dt));
            elapsed+=left;
            while(left>.0001){
                float h=(float)Math.min(left,1./60);
                left-=h;
                float bx=machine.x,bz=machine.z;
                machine.update(h,ground,obstacles);
                float moved=length(bx-machine.x,bz-machine.z);
                travelled+=moved;
                if(!machine.working()){pending=false;odometer=0;continue;}
                odometer+=moved;
                while(odometer>=STEP){
                    odometer-=STEP;
                    float px=machine.x-machine.wayX()*Machine.TAIL,pz=machine.z-machine.wayZ()*Machine.TAIL,q=machine.quality();
                    swept+=STEP*Machine.WIDTH;
                    work(px,pz,machine.heading,q,true);
                    Mark last=marks.isEmpty()?null:marks.get(marks.size()-1);
                    if(last!=null && pending && length(last.x-px,last.z-pz)<MARK)continue;
                    marks.add(new Mark(px,pz,machine.heading,q,pending));
                    pending=true;
                }
            }
        }
        private void work(float px,float pz,float heading,float quality,boolean count){
            // Un second passage finit ce que le premier, trop rapide, a laissé.
            float held=field.value(px,pz),better=1-(1-held)*(1-quality);
            field.stamp(px,pz,sin(heading),-cos(heading),Machine.WIDTH/2+SPILL,1.3f,better>.96f?1:better,dirty);
            if(!count || better<NEEDED)return;
            for(int k=0;k<7;k++){
                float side=-Machine.WIDTH/2+.4f+k*.8f;
                if(side>Machine.WIDTH/2-.4f)break;
                Near near=plan.nearest(px+cos(heading)*side,pz+sin(heading)*side);
                if(near==null)continue;
                Run run=plan.runs[near.run];
                if(!(near.distance<run.half))continue;
                int row=Math.min(run.rows()-1,(int)(near.along/4)),column=Math.max(0,Math.min(run.columns()-1,(int)((near.side+run.half)/2)));
                cells[near.run].set(row*run.columns()+column);
            }
        }
        /** Part damée d'un groupe de tronçons, de 0 à 1. */
        double progress(int[] runs){
            long total=0,done=0;
            for(int r:runs){total+=plan.runs[r].cells();done+=cells[r].cardinality();}
            return total==0?0:(double)done/total;
        }
        /** Une case vaut 8 m². */
        double groomed(){long n=0;for(BitSet b:cells)n+=b.cardinality();return n*8.;}

        private static final int FORMAT=0x44414d31;
        /** La trace suffit à retrouver la neige travaillée. */
        void save(DataOutputStream out)throws IOException{
            out.writeInt(FORMAT);out.writeInt(cells.length);
            for(float v:new float[]{machine.x,machine.z,machine.heading})out.writeFloat(v);
            for(double v:new double[]{swept,travelled,elapsed})out.writeDouble(v);
            out.writeInt(marks.size());
            for(Mark m:marks){out.writeFloat(m.x);out.writeFloat(m.z);out.writeFloat(m.heading);out.writeFloat(m.quality);out.writeBoolean(m.joined);}
            for(BitSet b:cells){long[] words=b.toLongArray();out.writeInt(words.length);for(long w:words)out.writeLong(w);}
        }
        static Shift load(DataInputStream in,Scene scene,Plan plan)throws IOException{
            if(in.readInt()!=FORMAT)throw new IOException("Format inconnu");
            // Plan mis à jour depuis : les cases sont recomptées d'après la trace.
            boolean same=in.readInt()==plan.runs.length;
            Shift s=new Shift(scene,plan,new Machine(in.readFloat(),in.readFloat(),in.readFloat()));
            s.swept=in.readDouble();s.travelled=in.readDouble();s.elapsed=in.readDouble();
            int count=in.readInt();
            for(int i=0;i<count;i++){
                Mark m=new Mark(in.readFloat(),in.readFloat(),in.readFloat(),in.readFloat(),in.readBoolean()),last=i>0?s.marks.get(i-1):null;
                s.marks.add(m);
                s.work(m.x,m.z,m.heading,m.quality,!same);
                if(m.joined && last!=null)for(int k=1;k<3;k++)s.work(last.x+(m.x-last.x)*k/3,last.z+(m.z-last.z)*k/3,m.heading,m.quality,!same);
            }
            if(same)for(int i=0;i<s.cells.length;i++){
                long[] words=new long[in.readInt()];
                for(int k=0;k<words.length;k++)words[k]=in.readLong();
                s.cells[i]=BitSet.valueOf(words);
            }
            s.dirty.clear();
            return s;
        }
    }
}
