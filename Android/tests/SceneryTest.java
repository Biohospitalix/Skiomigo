package fr.jgrosjean.skiomigo;

import java.nio.file.*;
import java.util.*;

/** Construit le décor de plusieurs pistes et vérifie les maillages. */
public class SceneryTest {
    /** Un appareil de chaque type autour de la piste, avec chaque constructeur. */
    static List<Resort.Lift> lifts(double[] track){
        List<Resort.Lift> out=new ArrayList<>();
        int n=track.length/3,k=0;
        double lat=track[3*n-3],lon=track[3*n-2];
        String[] brands={"Leitner","Doppelmayr","Poma","Bartholet","GMM","Montaz Mautino",null};
        for(Resort.Kind kind:Resort.Kind.values())for(boolean fast:new boolean[]{false,true}){
            Resort.Look look=new Resort.Look(kind,null,brands[k%7],fast?6:2,fast,fast,null,null,1800.,900);
            double a=k++*.45;
            out.add(new Resort.Lift("Essai "+k,kind,look,new double[]{lat+.0012*Math.sin(a),lon+.0017*Math.cos(a),lat+.008*Math.sin(a),lon+.011*Math.cos(a)}));
        }
        return out;
    }
    public static void main(String[] args)throws Exception{
        Relief.Atlas atlas=Parity.atlas();
        int number=0;
        for(String line:Files.readAllLines(Paths.get(args[0]))){
            String[] f=line.split("\t");
            double[] track=Arrays.stream(f[3].split(",")).mapToDouble(Double::parseDouble).toArray();
            Slope c=Slope.of(track,true,f[0],f[1].equals("true"),Slope.Event.GIANT,f[2].equals("true"));
            // Une piste sur deux en bosses, si elle est assez raide.
            c=number++%2==1 && c.snows().contains(Slope.Snow.MOGULS)?c.staged(Slope.Event.FREE,Slope.Snow.MOGULS):c.staged(c.best(Slope.Event.SUPERG));
            long began=System.nanoTime();
            Scenery s=new Scenery(c,new Relief(atlas,track[0],track[1]),lifts(track));
            int vertices=0,faces=0,trees=0;
            for(Map.Entry<String,Scenery.Mesh> e:s.meshes.entrySet()){
                Scenery.Mesh m=e.getValue();
                vertices+=m.count;faces+=m.corners>0?m.corners/3:m.count/3;
                java.nio.FloatBuffer p=java.nio.ByteBuffer.wrap(m.points()).order(java.nio.ByteOrder.LITTLE_ENDIAN).asFloatBuffer(),n=java.nio.ByteBuffer.wrap(m.normals()).order(java.nio.ByteOrder.LITTLE_ENDIAN).asFloatBuffer();
                while(p.hasRemaining()){assert Float.isFinite(p.get());}
                while(n.hasRemaining()){double l=Math.sqrt(Math.pow(n.get(),2)+Math.pow(n.get(),2)+Math.pow(n.get(),2));assert Math.abs(l-1)<.01:e.getKey()+" "+l;}
                assert m.flat==0 || m.flat==m.count:e.getKey();
                java.nio.IntBuffer i=java.nio.ByteBuffer.wrap(m.faces()).order(java.nio.ByteOrder.LITTLE_ENDIAN).asIntBuffer();
                // Face horaire vue du dessus pour le sol.
                if(e.getKey().matches("terrain.*|groomed.*|shoulder")){
                    java.nio.IntBuffer k=i.duplicate();
                    int wrong=0,total=0;
                    while(k.hasRemaining()){
                        float[] a=m.at(k.get()),b=m.at(k.get()),d=m.at(k.get());
                        float up=(b[2]-a[2])*(d[0]-a[0])-(b[0]-a[0])*(d[2]-a[2]);
                        total++;if(up>0)wrong++;
                    }
                    // Les accotements se replient à l'intérieur des lacets serrés.
                    assert wrong<=total*(e.getKey().equals("shoulder")?.12:.02)+3:e.getKey()+" "+wrong+"/"+total;
                }
                while(i.hasRemaining()){int v=i.get();assert v>=0 && v<m.count;}
            }
            for(List<float[]> l:Arrays.asList(s.near,s.far))for(float[] t:l)trees+=t.length/12;
            System.out.println(Math.round(c.length)+" m, "+c.event+" "+c.snow+", "+(System.nanoTime()-began)/1000000+" ms, sommets "+vertices+", faces "+faces+", sapins "+trees+", arrivée "+s.place+", relief seul "+(s.exposure[0]));
        }
    }
}
