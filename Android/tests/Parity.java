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
            List<String> events=new ArrayList<>();
            for(Slope.Event e:base.events()){
                events.add("\""+e.id+"\"");
                Slope c=base.staged(e);
                List<Double> gates=new ArrayList<>();
                for(Slope.Gate g:c.gates){gates.add(g.distance);gates.add(g.offset);gates.add(g.ramp()?g.jump:-1);}
                for(Descent.Style s:Descent.Style.values()){
                    Descent r=new Descent();
                    r.style=s;r.playing=true;
                    List<Double> lanes=new ArrayList<>();
                    for(int step=0;r.playing;step++){r.pilot(c,s==Descent.Style.ALPINE?17:24);r.advance(1./30,c);if(step%30==0)lanes.add(r.lane);}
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
            runs.append(index>0?",":"").append("{\"key\":\""+base.key+"\",\"bumps\":"+bumps(base)+",\"length\":"+base.length+",\"events\":"+events+"}");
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
        v.wind=.5f;v.glide=.7f;v.carve=.6f;v.scrape=.2f;v.tone=660;v.chimes=1;v.thud=.8f;v.thuds=1;v.falls=1;
        for(int i=0;i<44100;i++){float s=v.next();if(i%441==0)snow.add(s);}
        System.out.println("{\"runs\":["+runs+"],\"times\":["+times+"],\"grounds\":["+grounds+"],\"music\":"+notes+",\"snow\":"+snow+"}");
    }
}
