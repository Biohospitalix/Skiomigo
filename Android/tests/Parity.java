package fr.jgrosjean.skiomigo;

import java.io.*;
import java.nio.channels.FileChannel;
import java.nio.file.*;
import java.util.*;

/** Rejoue en Java les descentes calculées par le code iPhone. Voir comparer.mjs. */
public class Parity {
    static Relief.Archive archive(String name)throws IOException{
        try(FileChannel c=FileChannel.open(Paths.get("../Skiomigo/"+name+".bin"))){return new Relief.Archive(c.map(FileChannel.MapMode.READ_ONLY,0,c.size()));}
    }
    static Relief.Atlas atlas()throws IOException{return new Relief.Atlas(archive("mountains"),archive("europe-dem"),archive("ground"),archive("forests"),archive("buildings"),horizon());}
    /** Même contenu que sur iPhone, recompressé par assets.py. */
    static Relief.Archive horizon()throws IOException{
        try(FileChannel c=FileChannel.open(Paths.get(".local/assets/horizon.bin"))){return new Relief.Archive(c.map(FileChannel.MapMode.READ_ONLY,0,c.size()));}
    }
    static String bumps(Slope c){
        List<Double> out=new ArrayList<>();
        for(Slope.Bump b:c.bumps){out.add(b.distance);out.add(b.before);out.add(b.after);}
        return out.toString();
    }
    static String list(List<?> l){return l.toString();}
    public static void main(String[] args)throws Exception{
        Relief.Atlas atlas=atlas();
        if(args.length>1){
            // Durée des pistes courtes, comme Main.Bridge.lasting.
            for(String line:Files.readAllLines(Paths.get(args[0]))){
                String[] f=line.split("\t");
                Slope c=Slope.of(Arrays.stream(f[3].split(",")).mapToDouble(Double::parseDouble).toArray(),true,f[0],f[1].equals("true"),Slope.Event.GIANT,f[2].equals("true"));
                System.out.println(Descent.lasting(c));
            }
            return;
        }
        StringBuilder times=new StringBuilder(),grounds=new StringBuilder(),runs=new StringBuilder();
        long began=System.nanoTime();
        int index=0;
        for(String line:Files.readAllLines(Paths.get(args[0]))){
            String[] f=line.split("\t");
            double[] track=Arrays.stream(f[3].split(",")).mapToDouble(Double::parseDouble).toArray();
            Slope base=Slope.of(track,true,f[0],f[1].equals("true"),Slope.Event.GIANT,f[2].equals("true"));
            List<String> events=new ArrayList<>(),snows=new ArrayList<>(),keys=new ArrayList<>();
            List<Slope> stages=new ArrayList<>();
            for(Slope.Event e:base.events()){events.add("\""+e.id+"\"");if(!base.wild)stages.add(base.staged(e,Slope.Snow.GROOMED));}
            for(Slope.Snow s:base.snows()){snows.add("\""+s.id+"\"");if(s!=Slope.Snow.GROOMED)stages.add(base.staged(Slope.Event.GIANT,s));}
            List<Double> field=new ArrayList<>();
            Moguls moguls=stages.get(stages.size()-1).moguls;
            if(moguls!=null)for(int i=0;i<300;i++){
                double[] h=new double[2];
                moguls.height(base.length*i/299,(i%23-11)*.1,h);
                field.add(h[0]);field.add(h[1]);
            }
            for(Slope c:stages){
                keys.add("\""+c.key+"\"");
                List<Double> gates=new ArrayList<>();
                for(Slope.Gate g:c.gates){gates.add(g.distance);gates.add(g.offset);gates.add(g.ramp()?g.jump:-1);}
                for(Descent.Style s:Descent.Style.values()){
                    Descent r=new Descent();
                    r.style=s;r.playing=true;
                    List<Double> lanes=new ArrayList<>();
                    for(int step=0;r.playing;step++){r.pilot(c,s==Descent.Style.ALPINE?17:24);r.advance(1./30,c);if(step%30==0)lanes.addAll(Arrays.asList(r.lane,r.lift(),r.hover(),r.attitude()));}
                    times.append(times.length()>0?",":"").append("{\"time\":"+r.total()+",\"points\":"+r.points()+",\"falls\":"+r.falls+",\"jumps\":"+r.jumps+",\"top\":"+r.top+",\"gates\":"+list(gates)+",\"lane\":"+list(lanes)+"}");
                }
                for(Controls.Mode mode:Controls.Mode.values()){
                    int m=mode.ordinal();
                    Descent h=new Descent();
                    Controls fingers=new Controls();
                    Controls.Lesson lesson=new Controls.Lesson(mode);
                    fingers.mode(mode);
                    fingers.gain=new double[]{.75,1,1.3}[m%3];
                    h.event=c.event;h.arcade=mode==Controls.Mode.LANES;h.training=m%2==1;
                    h.playing=true;
                    fingers.restart();
                    List<Double> hands=new ArrayList<>();
                    for(int i=0;i<2400 && h.playing;i++){
                        int k=i%190;
                        if(k==20)fingers.began(1,60+i%3*110,300);
                        if(k>20 && k<110 && i%2==0)fingers.moved(1,180+150*Math.sin(i*.05),300+90*Math.sin(i*.031));
                        if(k==60)fingers.began(2,320,310);
                        if(k==95)fingers.ended(2);
                        if(k==110){if(i%380<190)fingers.ended(1);else fingers.cancelled(1);}
                        if(k==130){fingers.began(3,40,300);fingers.began(4,340,300);}
                        if(k==150)fingers.ended(3);
                        if(k==158)fingers.ended(4);
                        if(k==170){fingers.began(5,300,200);fingers.ended(5);}
                        fingers.update(1./60,1.2*Math.sin(i*.04),h);
                        h.advance(1./60,c);
                        lesson.watch(h,1./60);
                        if(i%20==0)hands.addAll(Arrays.asList(h.lane,h.steer,h.skid,h.spin,h.flip,lesson.index()+lesson.progress,h.bearing,h.sway()));
                    }
                    times.append(",{\"time\":"+h.total()+",\"points\":"+h.points()+",\"falls\":"+h.falls+",\"jumps\":"+h.jumps+",\"top\":"+h.top+",\"gates\":[],\"lane\":"+list(hands)+"}");
                }
                double[] ref=Descent.reference(c,Descent.Style.ALPINE);
                times.append(",{\"time\":"+ref[0]+",\"points\":"+(int)ref[1]+",\"falls\":0,\"jumps\":0,\"top\":0,\"gates\":[],\"lane\":[]}");
            }
            runs.append(index>0?",":"").append("{\"key\":\""+base.key+"\",\"bumps\":"+bumps(base)+",\"length\":"+base.length+",\"events\":"+events+",\"snows\":"+snows+",\"field\":"+field+",\"keys\":"+keys+"}");
            Relief dem=new Relief(atlas,track[0],track[1]);
            List<Double> samples=new ArrayList<>();
            List<Boolean> forest=new ArrayList<>();
            for(int i=0;i<400;i++){
                double x=(i%20-10)*613+7,z=(i/20-10)*587-3,h=dem.height(x,z);
                samples.add(Double.isNaN(h)?-1:h);
                forest.add(dem.forest(x*.3,z*.3));
            }
            // Panorama et nature du sol, jusqu'à 25 km.
            List<Double> wide=new ArrayList<>();
            for(int i=0;i<900;i++){
                double x=(i%30-15)*1671+5,z=(i/30-15)*1653-9,h=dem.height(x,z);
                float[] land=dem.land(x,z);
                wide.add(Double.isNaN(h)?-1:h);
                for(int k=0;k<4;k++)wide.add(land==null?-1.:land[k]);
            }
            List<Float> houses=new ArrayList<>();
            for(float[] h:dem.buildings(-900,-700,900,700))for(float v:h)houses.add(v);
            double b=dem.height(0,0);
            if(Double.isNaN(b))b=0;
            float[] centers=dem.centers(base,b);
            int m=centers.length/3/2*3;
            List<Float> flat=new ArrayList<>(),sun=new ArrayList<>();
            for(float v:centers)flat.add(v);
            for(float[] s:new float[][]{Relief.MORNING,Relief.EVENING})sun.add(dem.visibility(s,centers[m],centers[m+1],centers[m+2],b));
            grounds.append(index>0?",":"").append("{\"wide\":"+wide+",\"samples\":"+samples+",\"forest\":"+forest+",\"centers\":"+flat+",\"sun\":"+sun+",\"houses\":"+houses+"}");
            index++;
        }
        System.err.println("Calculs Java : "+(System.nanoTime()-began)/1000000+" ms");
        float[] music=Sound.Music.render(44100);
        List<Float> notes=new ArrayList<>(),snow=new ArrayList<>();
        for(int i=0;i<music.length;i+=997)notes.add(music[i]);
        Sound.Snow v=new Sound.Snow(44100);
        v.wind=.5f;v.glide=.7f;v.carve=.6f;v.scrape=.2f;v.tone=660;v.chimes=1;v.thud=.8f;v.thuds=1;v.falls=1;v.motor=.6f;v.strain=.4f;
        for(int i=0;i<44100;i++){float s=v.next();if(i%441==0)snow.add(s);}
        StringBuilder groomed=new StringBuilder(),relived=new StringBuilder();
        List<String> names=new ArrayList<>(),colors=new ArrayList<>();
        List<double[]> lines=new ArrayList<>();
        for(String line:Files.readAllLines(Paths.get(new File(args[0]).getParent(),"domaine.tsv"))){
            String[] f=line.split("\t",-1);
            names.add(f[0]);colors.add(f[1]);lines.add(Arrays.stream(f[2].split(",")).mapToDouble(Double::parseDouble).toArray());
        }
        Groom.Plan plan=Groom.Plan.of(names,colors,lines);
        for(Groom.Scene scene:Groom.Scene.values()){
            Groom.Ground ground=new Groom.Ground(plan,scene,atlas);
            Groom.Run run=null;
            for(Groom.Run r:plan.runs)if(run==null && r.name.equals("Edelweiss") && r.length()>500)run=r;
            List<Float> near=new ArrayList<>(),field=new ArrayList<>(),drive=new ArrayList<>();
            for(int i=0;i<4000;i++){
                float x=plan.lowX+(plan.highX-plan.lowX)*(i%63/62f),z=plan.lowZ+(plan.highZ-plan.lowZ)*(i/63/63f);
                Groom.Near n=plan.nearest(x,z);
                near.addAll(n==null?Arrays.asList(-1f,0f,0f,0f):Arrays.asList((float)n.run,n.along,n.side,n.distance));
                if(i%4==0)field.addAll(Arrays.asList(ground.natural(x,z),ground.bench(x,z,n),ground.raw(x,z,n)));
            }
            for(int i=0;i*1.3f<=run.length();i++){
                float d=i*1.3f;
                float[] at=run.at(d);
                float x=at[0]-at[3]*Groom.sin(d)*9,z=at[1]+at[2]*Groom.sin(d)*9;
                Groom.Near n=plan.nearest(x,z);
                field.addAll(Arrays.asList(ground.natural(x,z),ground.bench(x,z,n),ground.raw(x,z,n)));
            }
            float[] start=run.at(20),rock=run.at(150);
            Groom.Shift shift=new Groom.Shift(scene,plan,new Groom.Machine(start[0],start[1],(float)Math.atan2(start[2],-start[3])));
            for(int i=0;i<60*75;i++){
                float t=i/60f;
                Groom.Machine m=shift.machine;
                m.lever=t<30?.7f:t<45?1:t<52?0:t<60?-.8f:.6f;
                Groom.Near axis=plan.nearest(m.x,m.z);
                Groom.Run line=plan.runs[axis.run];
                float[] goal=line.at(Math.min(line.length(),axis.along+12));
                float gx=goal[0]-m.x,gz=goal[1]-m.z;
                m.steer=Math.max(-1,Math.min(1,(float)Math.atan2(gx*Groom.cos(m.heading)+gz*Groom.sin(m.heading),gx*m.wayX()+gz*m.wayZ())*2+.5f*Groom.sin(t*.5f)));
                m.tiller=!(t>38 && t<42);
                shift.update(1./60,ground,new float[]{rock[0],rock[1],1.5f});
                if(i%60==0)drive.addAll(Arrays.asList(m.x,m.z,m.heading,m.speed,m.grade,m.cross,ground.surface(m.x-m.wayX()*Groom.Machine.TAIL,m.z-m.wayZ()*Groom.Machine.TAIL,shift.field)));
            }
            List<Long> order=new ArrayList<>(shift.field.tiles.keySet());
            order.sort((a,b)->Groom.keyX(a)!=Groom.keyX(b)?Groom.keyX(a)-Groom.keyX(b):Groom.keyZ(a)-Groom.keyZ(b));
            List<Integer> tiles=new ArrayList<>();
            for(long k:order){int sum=0;for(byte b:shift.field.tiles.get(k))sum+=b&255;tiles.addAll(Arrays.asList(Groom.keyX(k),Groom.keyZ(k),sum));}
            ByteArrayOutputStream file=new ByteArrayOutputStream();
            shift.save(new DataOutputStream(file));
            Groom.Shift back=Groom.Shift.load(new DataInputStream(new ByteArrayInputStream(file.toByteArray())),scene,plan);
            if(back.groomed()!=shift.groomed() || back.marks.size()!=shift.marks.size() || back.machine.heading!=shift.machine.heading || back.swept!=shift.swept)throw new AssertionError("Sauvegarde");
            List<Float> again=new ArrayList<>();
            for(Groom.Mark m:shift.marks)again.add(back.field.value(m.x,m.z));
            groomed.append(groomed.length()>0?",":"").append("{\"runs\":"+plan.runs.length+",\"near\":"+near+",\"ground\":"+field+",\"drive\":"+drive+",\"marks\":"+shift.marks.size()+",\"cells\":"+(int)(shift.groomed()/8)+",\"swept\":"+shift.swept+",\"tiles\":"+tiles+",\"back\":"+again+"}");
        }
        for(String line:Files.readAllLines(Paths.get(new File(args[0]).getParent(),"descentes.tsv"))){
            double[] flat=Arrays.stream(line.split(",")).mapToDouble(Double::parseDouble).toArray();
            double[][] points=new double[flat.length/5][];
            for(int i=0;i<points.length;i++)points[i]=Arrays.copyOfRange(flat,5*i,5*i+5);
            Relive r=Relive.of(points,names,colors,lines,atlas);
            List<String> parts=new ArrayList<>();
            List<Double> states=new ArrayList<>();
            if(r!=null){
                for(Relive.Stretch s:r.stretches)parts.add("\""+s.name+"/"+s.difficulty+"\"");
                for(int i=0;i*.37<=r.duration();i++){
                    Relive.State s=r.state(i*.37);
                    Descent q=new Descent();
                    r.show(q,i*.37,true);
                    states.addAll(Arrays.asList(s.distance,s.lane,s.lateral,s.turning,s.speed,q.steer,q.tuck,q.grade,q.bearing));
                }
            }
            relived.append(relived.length()>0?",":"").append("{\"title\":\""+(r==null?"-":r.title())+"\",\"key\":\""+(r==null?"":r.course.key)+"\",\"length\":"+(r==null?0:r.course.length)+",\"stretches\":"+parts+",\"states\":"+states+",\"highlight\":"+(r==null?0:r.highlight(20))+"}");
        }
        System.out.println("{\"groomed\":["+groomed+"],\"relived\":["+relived+"],\"runs\":["+runs+"],\"times\":["+times+"],\"grounds\":["+grounds+"],\"music\":"+notes+",\"snow\":"+snow+"}");
    }
}
