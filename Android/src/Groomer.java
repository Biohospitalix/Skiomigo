package fr.jgrosjean.skiomigo;

import fr.jgrosjean.skiomigo.Groom.Field;
import fr.jgrosjean.skiomigo.Groom.Ground;
import fr.jgrosjean.skiomigo.Groom.Machine;
import fr.jgrosjean.skiomigo.Groom.Mark;
import fr.jgrosjean.skiomigo.Groom.Near;
import fr.jgrosjean.skiomigo.Groom.Plan;
import fr.jgrosjean.skiomigo.Groom.Run;
import fr.jgrosjean.skiomigo.Groom.Scene;
import fr.jgrosjean.skiomigo.Groom.Shift;
import java.io.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.*;

/** Partie de dameuse : conduite, affichage, sauvegarde et décor refait en arrière-plan.
 *  Portage de GroomSession et de GroomStage. Godot dessine ce que `step` et `news` lui donnent. */
final class Groomer {
    /** Les tronçons du même nom et de la même couleur forment une piste. */
    static final class Group {
        final String name,difficulty;
        int[] runs;
        float length;
        Group(String name,String difficulty){this.name=name;this.difficulty=difficulty;runs=new int[0];}
    }
    /** Décor autour de l'engin, et ce qui l'arrête : arbres, pylônes et bâtiments. */
    static final class Sector {
        final float x,z;
        final Scenery world;
        final float[] obstacles;
        Sector(float x,float z,Scenery world,float[] obstacles){this.x=x;this.z=z;this.world=world;this.obstacles=obstacles;}
    }
    final Plan plan;
    final List<Group> groups=new ArrayList<>();
    final int[] owner;
    final Scene scene;
    Shift shift;
    private final Ground ground,scout,paver;
    final float base;
    private final List<Resort.Lift> lifts;
    private final File file;
    private final Set<Integer> done=new HashSet<>();
    private double unsaved;
    /** Dernière piste terminée, à lire une fois. Nul s'il n'y en a pas. */
    String finished;

    Groomer(Plan plan,Scene scene,Relief.Atlas atlas,List<Resort.Lift> lifts,File file){
        this.plan=plan;this.scene=scene;this.lifts=lifts;this.file=file;
        ground=new Ground(plan,scene,atlas);scout=new Ground(plan,scene,atlas);paver=new Ground(plan,scene,atlas);
        base=ground.natural(0,0);
        owner=new int[plan.runs.length];
        Map<String,Integer> known=new HashMap<>();
        for(int i=0;i<owner.length;i++){
            Run run=plan.runs[i];
            String key=run.name.isEmpty()?"#"+i:run.name+run.difficulty;
            Integer g=known.get(key);
            if(g==null){known.put(key,g=groups.size());groups.add(new Group(run.name,run.difficulty));}
            Group group=groups.get(g);
            group.runs=Arrays.copyOf(group.runs,group.runs.length+1);
            group.runs[group.runs.length-1]=i;
            group.length+=run.length();
            owner[i]=g;
        }
        if(file!=null && file.isFile())try(DataInputStream in=new DataInputStream(new BufferedInputStream(new FileInputStream(file)))){shift=Shift.load(in,scene,plan);}
        catch(IOException | RuntimeException e){shift=null;}
        if(shift==null){
            Group first=null;
            for(Group g:groups)if(!g.name.isEmpty() && g.difficulty.equals("easy") && (first==null || g.length>first.length))first=g;
            if(first==null)for(Group g:groups)if(first==null || g.length>first.length)first=g;
            shift=new Shift(scene,plan,start(first));
        }
        for(int i=0;i<groups.size();i++)if(shift.progress(groups.get(i).runs)>=.95)done.add(i);
    }

    /** Engin en haut de la piste, tourné vers le bas. */
    private Machine start(Group group){
        Run run=null;
        for(int r:group.runs)if(run==null || plan.runs[r].length()>run.length())run=plan.runs[r];
        int last=run.x.length-1;
        boolean down=ground.natural(run.x[0],run.z[0])>=ground.natural(run.x[last],run.z[last]);
        float length=run.length();
        float[] at=run.at(down?Math.min(20,length/3):Math.max(length-20,length*2/3));
        float wx=down?at[2]:-at[2],wz=down?at[3]:-at[3];
        return new Machine(at[0],at[1],(float)Math.atan2(wx,-wz));
    }
    void join(int group){
        boolean tiller=shift.machine.tiller;
        shift.machine=start(groups.get(group));
        shift.machine.tiller=tiller;
        fresh=true;
    }
    /** Rendre la neige intacte sur tout le domaine. */
    void restart(){
        if(file!=null)file.delete();
        Machine old=shift.machine,now=new Machine(old.x,old.z,old.heading);
        now.tiller=old.tiller;
        shift=new Shift(scene,plan,now);
        done.clear();
        laid=0;woven.clear();
        epoch++;
        stale.addAll(shown);
        news.add("clear");
    }
    void save(){
        unsaved=0;
        if(file==null || shift.travelled<=5)return;
        File draft=new File(file.getPath()+".partiel");
        try(DataOutputStream out=new DataOutputStream(new BufferedOutputStream(new FileOutputStream(draft)))){shift.save(out);}
        catch(IOException e){draft.delete();return;}
        if(!draft.renameTo(file))draft.delete();
    }
    double total(){
        int[] all=new int[plan.runs.length];
        for(int i=0;i<all.length;i++)all[i]=i;
        return shift.progress(all);
    }
    /** Piste la plus proche d'un point touché sur le plan, ou -1. */
    int nearest(float x,float z){
        int found=-1;
        float best=220;
        for(int r=0;r<plan.runs.length;r++){
            Run run=plan.runs[r];
            for(int i=0;i<run.x.length;i++){float d=Groom.length(run.x[i]-x,run.z[i]-z);if(d<best){best=d;found=owner[r];}}
        }
        return found;
    }
    /** Conduite automatique, pour les prises de vue et les essais. */
    void pilot(){
        Machine m=shift.machine;
        m.lever=.7f;
        Near near=plan.nearest(m.x,m.z);
        if(near==null)return;
        Run run=plan.runs[near.run];
        float[] way=run.at(near.along);
        float sign=way[2]*m.wayX()+way[3]*m.wayZ()>=0?1:-1;
        float[] at=run.at(Math.max(0,Math.min(run.length(),near.along+sign*14)));
        float gx=at[0]-m.x,gz=at[1]-m.z;
        m.steer=Math.max(-1,Math.min(1,(float)Math.atan2(gx*Groom.cos(m.heading)+gz*Groom.sin(m.heading),gx*m.wayX()+gz*m.wayZ())*2.2f));
    }

    // Image suivante : conduite, appuis sur la neige et caméra.
    private boolean fresh=true;
    private float height,backX,backZ=-1,eyeX,eyeY,eyeZ;
    private float[] tilt={0,0,0,1};
    /** Hauteur d'appui des chenilles : la neige fraîche se tasse sous l'engin. */
    private float rest(float x,float z){
        Near near=plan.nearest(x,z);
        float done=shift.field.value(x,z);
        return ground.bench(x,z,near)-base+(done>=.999f?Ground.PACKED:ground.raw(x,z,near)*.5f*(1-done)+Ground.PACKED*done);
    }
    private float side(Machine m,float s,float from,float to){
        float sum=0,rx=Groom.cos(m.heading),rz=Groom.sin(m.heading);
        for(int i=0;i<4;i++){float d=from+(to-from)*i/3;sum+=rest(m.x+rx*s+m.wayX()*d,m.z+rz*s+m.wayZ()*d);}
        return sum/4;
    }
    private static float ease(float rate,float dt){return 1-(float)Math.exp(-rate*dt);}
    private static float[] quaternion(float[] x,float[] y,float[] z){
        float t=x[0]+y[1]+z[2];
        float[] q;
        if(t>0){float s=(float)Math.sqrt(t+1)*2;q=new float[]{(y[2]-z[1])/s,(z[0]-x[2])/s,(x[1]-y[0])/s,s/4};}
        else if(x[0]>y[1] && x[0]>z[2]){float s=(float)Math.sqrt(1+x[0]-y[1]-z[2])*2;q=new float[]{s/4,(y[0]+x[1])/s,(z[0]+x[2])/s,(y[2]-z[1])/s};}
        else if(y[1]>z[2]){float s=(float)Math.sqrt(1+y[1]-x[0]-z[2])*2;q=new float[]{(y[0]+x[1])/s,s/4,(z[1]+y[2])/s,(z[0]-x[2])/s};}
        else{float s=(float)Math.sqrt(1+z[2]-x[0]-y[1])*2;q=new float[]{(z[0]+x[2])/s,(z[1]+y[2])/s,s/4,(x[1]-y[0])/s};}
        return q;
    }
    /** Interpolation de quaternions. Les deux images se suivent : normaliser suffit. */
    private static float[] blend(float[] a,float[] b,float t){
        float dot=0,l=0;
        for(int i=0;i<4;i++)dot+=a[i]*b[i];
        float[] out=new float[4];
        for(int i=0;i<4;i++){out[i]=a[i]*(1-t)+(dot<0?-b[i]:b[i])*t;l+=out[i]*out[i];}
        for(int i=0;i<4;i++)out[i]/=(float)Math.sqrt(l);
        return out;
    }
    /** Avance d'une image. `wide` : téléphone couché. Renvoie les valeurs lues par dameuse.gd, dans l'ordre de son énumération. */
    double[] step(double dt,float lever,float steer,boolean tiller,boolean wide){
        Machine m=shift.machine;
        m.lever=lever;m.steer=steer;m.tiller=tiller;
        shift.update(dt,ground,around(m));
        unsaved+=dt;
        if(unsaved>20)save();
        float h=(float)dt,wx=m.wayX(),wz=m.wayZ(),rx=Groom.cos(m.heading),rz=Groom.sin(m.heading);
        // Appuis : moyenne sur la longueur de chaque chenille.
        float front=(side(m,-1.6f,.3f,2.4f)+side(m,1.6f,.3f,2.4f))/2,rear=(side(m,-1.6f,-2.4f,-.3f)+side(m,1.6f,-2.4f,-.3f))/2;
        float l=side(m,-1.6f,-2.2f,2.2f),r=side(m,1.6f,-2.2f,2.2f);
        float[] ahead=Scenery.unit(new float[]{wx*2.7f,front-rear,wz*2.7f}),across=Scenery.unit(new float[]{rx*3.2f,r-l,rz*3.2f});
        float[] up=Scenery.unit(Scenery.cross(across,ahead)),flat=Scenery.cross(ahead,up);
        float[] aim=quaternion(flat,up,Scenery.mul(ahead,-1));
        float goal=(front+rear)/2;
        tilt=fresh?aim:blend(tilt,aim,ease(7,h));
        height+=(goal-height)*(fresh?1:ease(9,h));
        // Caméra derrière l'engin, assez haute pour voir le velours.
        if(fresh){backX=wx;backZ=wz;}
        else{
            float k=ease(2.1f,h),x=backX+(wx-backX)*k,z=backZ+(wz-backZ)*k,n=Groom.length(x,z);
            if(n>.01f){backX=x/n;backZ=z/n;}
        }
        float far=wide?13:18,sx=m.x-backX*far,sz=m.z-backZ*far;
        float sy=Math.max(height+(wide?5.4f:8.2f),ground.surface(sx,sz,shift.field)-base+2.2f),k=fresh?1:ease(5,h);
        eyeX+=(sx-eyeX)*k;eyeY+=(sy-eyeY)*k;eyeZ+=(sz-eyeZ)*k;
        float reach=wide?12:7,fx=m.x+backX*reach,fz=m.z+backZ*reach,fy=(ground.natural(fx,fz)-base)*.6f+height*.4f+.6f;
        fresh=false;
        float untouched=(1-shift.field.value(m.x+wx*3.8f,m.z+wz*3.8f))*(plan.nearest(m.x,m.z)==null?.4f:.6f);
        prepare(m.x,m.z);
        // Piste sous la fraise, avancement et avertissement.
        float cx=m.x-wx*Machine.TAIL,cz=m.z-wz*Machine.TAIL;
        Near near=plan.nearest(cx,cz);
        if(near!=null && near.distance>=plan.runs[near.run].half+4)near=null;
        int group=near==null?-1:owner[near.run];
        double share=group<0?0:shift.progress(groups.get(group).runs);
        if(share>=.95 && done.add(group))finished=groups.get(group).name;
        int notice=m.slipping?2:m.working() && m.quality()<.85f?1:near==null && m.working()?3:0;
        return new double[]{m.x,height,m.z,tilt[0],tilt[1],tilt[2],tilt[3],eyeX,eyeY,eyeZ,fx,fy,fz,
            m.speed,m.grade,m.working()?1:0,untouched,group,share,shift.groomed()/10000,notice,m.hit?1:0,m.heading};
    }
    private float[] around(Machine m){
        Sector s=sector;
        if(s==null)return Shift.FREE;
        float[] all=s.obstacles,out=Shift.FREE;
        int n=0;
        for(int i=0;i+2<all.length;i+=3)if(Groom.length(all[i]-m.x,all[i+1]-m.z)<all[i+2]+12){
            if(out.length<n+3)out=Arrays.copyOf(out,n+30);
            out[n++]=all[i];out[n++]=all[i+1];out[n++]=all[i+2];
        }
        return Arrays.copyOf(out,n);
    }

    // Décor : secteurs, carreaux d'un mètre autour de l'engin et rubans de velours.
    static final int RADIUS=3,STRIP=60;
    private final ExecutorService work=Executors.newFixedThreadPool(2);
    private Future<Sector> scouting;
    private Future<Map<String,Scenery.Mesh>> paving,weaving;
    volatile Sector sector;
    private final Set<Long> shown=new HashSet<>(),stale=new HashSet<>();
    private boolean placed,moving;
    private int zoneX,zoneZ,nextX,nextZ,laid,weaved,epoch,wovenEpoch;
    private final Set<Integer> woven=new HashSet<>();
    private final List<String> news=new ArrayList<>();
    private Map<String,Scenery.Mesh> meshes=new HashMap<>();

    /** Changements à dessiner depuis le dernier appel : « clear », « sector », « tile x z », « drop x z », « hole x z demi-côté », « strip n ». */
    String[] news(){String[] out=news.toArray(new String[0]);news.clear();return out;}
    /** Maillage d'un carreau ou d'un ruban annoncé, à lire avant l'image suivante. */
    Scenery.Mesh mesh(String name){return meshes.get(name);}
    void close(){save();work.shutdownNow();}

    private static <T> T ready(Future<T> task){
        try{return task.get();}
        catch(InterruptedException | CancellationException e){return null;}
        catch(ExecutionException e){throw new IllegalStateException(e.getCause());}
    }
    private boolean inside(long k,int x,int z){return Math.abs(Groom.keyX(k)-x)<=RADIUS && Math.abs(Groom.keyZ(k)-z)<=RADIUS;}
    private void prepare(float x,float z){
        meshes=new HashMap<>();
        if(scouting!=null && scouting.isDone()){
            Sector found=ready(scouting);
            scouting=null;
            if(found!=null){sector=found;news.add("sector");}
        }
        if(scouting==null && !work.isShutdown() && (sector==null || Groom.length(sector.x-x,sector.z-z)>260))scouting=work.submit(()->sector(x,z));
        stale.addAll(shift.dirty);
        shift.dirty=new HashSet<>();
        if(paving!=null && paving.isDone()){
            Map<String,Scenery.Mesh> made=ready(paving);
            paving=null;
            if(made!=null){
                meshes.putAll(made);
                for(String name:made.keySet()){news.add(name);String[] f=name.split(" ");shown.add(Groom.key(Integer.parseInt(f[1]),Integer.parseInt(f[2])));}
                if(moving){
                    placed=true;zoneX=nextX;zoneZ=nextZ;
                    for(Iterator<Long> i=shown.iterator();i.hasNext();){
                        long k=i.next();
                        if(!inside(k,zoneX,zoneZ)){i.remove();news.add("drop "+Groom.keyX(k)+" "+Groom.keyZ(k));}
                    }
                    news.add("hole "+(zoneX+.5f)*Field.SIDE+" "+(zoneZ+.5f)*Field.SIDE+" "+((RADIUS+.5f)*Field.SIDE-.02f));
                }
            }
        }
        if(paving==null && !work.isShutdown())pave(x,z);
        if(weaving!=null && weaving.isDone()){
            Map<String,Scenery.Mesh> made=ready(weaving);
            weaving=null;
            if(made!=null && wovenEpoch==epoch){meshes.putAll(made);news.addAll(made.keySet());laid=weaved;}
        }
        if(weaving==null && !work.isShutdown() && shift.marks.size()>laid)weave();
    }
    private void pave(float x,float z){
        int hereX=(int)Math.floor(x)>>5,hereZ=(int)Math.floor(z)>>5;
        // Un carreau d'avance suffit : ne pas bouger la zone pour un simple aller-retour.
        moving=!placed || Math.abs(zoneX-hereX)>1 || Math.abs(zoneZ-hereZ)>1;
        nextX=moving?hereX:zoneX;nextZ=moving?hereZ:zoneZ;
        Set<Long> wanted=new LinkedHashSet<>();
        for(long k:stale)if(inside(k,nextX,nextZ))wanted.add(k);
        stale.clear();
        if(moving)for(int i=-RADIUS;i<=RADIUS;i++)for(int j=-RADIUS;j<=RADIUS;j++){long k=Groom.key(nextX+i,nextZ+j);if(!shown.contains(k))wanted.add(k);}
        if(!moving && wanted.isEmpty())return;
        Field field=shift.field;
        paving=work.submit(()->{
            Map<String,Scenery.Mesh> out=new LinkedHashMap<>();
            synchronized(paver){for(long k:wanted)out.put("tile "+Groom.keyX(k)+" "+Groom.keyZ(k),tile(Groom.keyX(k),Groom.keyZ(k),field));}
            return out;
        });
    }
    /** Rubans par tronçons de 60 repères. Seul le dernier est refait. */
    private void weave(){
        int first=Math.max(0,laid-1)/STRIP,count=shift.marks.size(),last=(count-1)/STRIP,from=Math.max(0,first*STRIP-1);
        // À la reprise d'une longue partie, rendre les rubans par paquets.
        last=Math.min(last,first+20);
        int end=Math.min(count,(last+1)*STRIP),stop=last;
        List<Mark> marks=new ArrayList<>(shift.marks.subList(from,end));
        weaved=end;wovenEpoch=epoch;
        weaving=work.submit(()->{
            Map<String,Scenery.Mesh> out=new LinkedHashMap<>();
            for(int k=first;k<=stop;k++){
                int a=Math.max(0,k*STRIP-1),b=Math.min(end,(k+1)*STRIP);
                Scenery.Mesh m;
                synchronized(paver){m=ribbon(marks.subList(a-from,b-from),a);}
                if(m!=null)out.put("strip "+k,m);
            }
            return out;
        });
    }

    private final Map<Long,float[][]> patches=new HashMap<>();
    /** Carreau de 32 m, un point par mètre. Coordonnées locales au coin nord-ouest. */
    Scenery.Mesh tile(int kx,int kz,Field field){
        int side=Field.SIDE,e=side+3,n=side+1;
        float[][] patch=patches.get(Groom.key(kx,kz));
        if(patch==null){
            patch=new float[2][e*e];
            for(int z=0;z<e;z++)for(int x=0;x<e;x++){
                float px=kx*side+x-1,pz=kz*side+z-1;
                Near near=plan.nearest(px,pz);
                patch[0][z*e+x]=paver.bench(px,pz,near)-base;
                patch[1][z*e+x]=paver.raw(px,pz,near);
            }
            if(patches.size()>240)patches.clear();
            patches.put(Groom.key(kx,kz),patch);
        }
        float[] done=new float[e*e],y=new float[e*e],raw=patch[1];
        for(int z=0;z<e;z++)for(int x=0;x<e;x++){
            int k=z*e+x;
            done[k]=field.at(kx*side+x-1,kz*side+z-1);
            y[k]=patch[0][k]+raw[k]*(1-done[k])+Ground.PACKED*done[k];
        }
        Scenery.Mesh m=new Scenery.Mesh();
        for(int z=0;z<n;z++)for(int x=0;x<n;x++){
            int k=(z+1)*e+x+1;
            float[] up=Scenery.unit(new float[]{y[k-1]-y[k+1],2,y[k-e]-y[k+e]});
            // Creux et bosses : la neige tassée des creux est plus bleue.
            float mean=(y[k-1]+y[k+1]+y[k-e]+y[k+e])/4;
            m.tint(m.add(x,y[k],z,up[0],up[1],up[2]),done[k],.5f+(raw[k]-.32f)*1.1f,.5f+(y[k]-mean)*4);
            if(x>0 && z>0){int c=z*n+x;m.face(c-n-1,c-n,c-1);m.face(c-n,c,c-1);}
        }
        // Jupe : ferme le raccord avec la grille moyenne.
        for(int edge=0;edge<4;edge++){
            int first=m.count;
            for(int i=0;i<n;i++){
                int k=edge==0?i:edge==1?(n-1)*n+i:edge==2?i*n:i*n+n-1;
                m.copy(k,-1.6f);
                if(i>0){
                    int p=edge<2?k-1:k-n,c=first+i;
                    // Tournée vers l'extérieur.
                    if(edge==1 || edge==2){m.face(p,k,c-1);m.face(k,c,c-1);}else{m.face(p,c-1,k);m.face(k,c-1,c);}
                }
            }
        }
        return m;
    }
    private static final float[] ACROSS={-2.8f,-1.4f,0,1.4f,2.8f};
    /** Passage de la fraise, posé juste au-dessus de la neige damée. Nul si rien n'est à montrer. */
    Scenery.Mesh ribbon(List<Mark> marks,int start){
        Scenery.Mesh m=new Scenery.Mesh();
        int lane=0;
        for(int i=0;i<marks.size();i++){
            Mark mark=marks.get(i);
            if(!mark.joined)lane++;
            float rx=Groom.cos(mark.heading),rz=Groom.sin(mark.heading);
            int first=m.count;
            for(float s:ACROSS){
                float x=mark.x+rx*s,z=mark.z+rz*s;
                // Deux passages qui se chevauchent n'ont jamais la même hauteur.
                m.add(x,paver.bench(x,z,plan.nearest(x,z))-base+Ground.PACKED+.03f+(start/60+lane)%5*.007f,z,0,1,0);
                m.uv(s/4,(start+i)*Shift.MARK/4);
            }
            if(i==0 || !mark.joined || mark.quality<Shift.NEEDED)continue;
            for(int k=0;k<4;k++){int a=first-5+k,c=first+k;m.face(a,c,a+1);m.face(a+1,c,c+1);}
        }
        if(m.corners==0)return null;
        m.soften();
        return m;
    }
    private Sector sector(float x,float z)throws InterruptedException{
        List<float[]> obstacles=new ArrayList<>();
        Scenery world=new Scenery(scout,x,z,base,lifts,obstacles);
        float[] flat=new float[3*obstacles.size()];
        for(int i=0;i<obstacles.size();i++)System.arraycopy(obstacles.get(i),0,flat,3*i,3);
        return new Sector(x,z,world,flat);
    }
}
