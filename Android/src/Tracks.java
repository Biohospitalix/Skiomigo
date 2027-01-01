package fr.jgrosjean.skiomigo;

import android.content.Context;
import java.io.*;
import java.util.*;
import org.json.*;
import static fr.jgrosjean.skiomigo.Engine.*;

final class Tracks {
    static File file(Context c,long id){return new File(c.getFilesDir(),id+".ski");}
    static Engine read(Context c,long id)throws IOException{
        Engine e=new Engine();
        try(DataInputStream in=new DataInputStream(new BufferedInputStream(new FileInputStream(file(c,id))))){
            while(true){
                e.readPoint(in);
            }
        }catch(EOFException end){return e;}
    }
    static JSONObject summary(Engine e,long id,int weight,boolean full){
        try{
            Stats s=e.stats(weight);
            JSONObject o=new JSONObject().put("id",id).put("runs",s.runs).put("lifts",s.lifts)
                .put("drop",s.drop).put("distance",s.distance).put("ascent",s.ascent).put("duration",s.duration)
                .put("max",s.max).put("average",s.average).put("cal",s.calories).put("phase",e.phase);
            Point p=e.last();
            if(p==null)return o;
            o.put("lat",p.lat).put("lon",p.lon).put("alt",p.alt).put("speed",p.speed).put("time",p.time).put("top",e.top);
            JSONArray profile=new JSONArray();
            for(int i=0;i<e.points.size();i+=Math.max(1,e.points.size()/75))profile.put((int)e.points.get(i).alt);
            o.put("profile",profile);
            if(full){
                JSONArray points=new JSONArray(),segments=new JSONArray();
                for(Point q:e.points)points.put(new JSONArray().put(q.lat).put(q.lon).put(q.alt).put(q.speed).put(q.time));
                for(int[] a:e.segments())segments.put(new JSONArray(a));
                o.put("points",points).put("segments",segments);
            }
            return o;
        }catch(JSONException bad){throw new IllegalStateException(bad);}
    }
    static void export(Context c,long id,OutputStream dest)throws IOException{
        try(Writer w=new BufferedWriter(new OutputStreamWriter(dest,"UTF-8"))){
            w.write("<?xml version=\"1.0\" encoding=\"UTF-8\"?><gpx version=\"1.1\" creator=\"Skiomigo\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><trkseg>");
            long prev=0;
            for(Point p:read(c,id).points){
                if(prev!=0 && p.time-prev>30000)w.write("</trkseg><trkseg>");
                w.write("<trkpt lat=\""+p.lat+"\" lon=\""+p.lon+"\"><ele>"+p.alt+"</ele><time>"+java.time.Instant.ofEpochMilli(p.time)+"</time></trkpt>");
                prev=p.time;
            }
            w.write("</trkseg></trk></gpx>");
        }
    }
}
