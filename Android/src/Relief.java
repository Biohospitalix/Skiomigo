package fr.jgrosjean.skiomigo;

import java.nio.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.zip.*;

/** Altitudes et forêts locales. Portage de SkiTerrain, utilisable depuis plusieurs fils. */
final class Relief {
    /** Fichier SKI1 : en-tête de 10 octets puis DEFLATE brut, pour chaque tuile. */
    static final class Archive {
        private final ByteBuffer data;
        private final Map<Long,int[]> ranges=new HashMap<>();
        Archive(ByteBuffer source){
            data=source.slice().order(ByteOrder.LITTLE_ENDIAN);
            if(data.limit()<4 || data.getInt(0)!=0x31494b53)return;
            int i=4;
            while(i+10<=data.limit()){
                int size=data.getInt(i+6);
                long key=key(data.getShort(i)&65535,data.getShort(i+2)&65535,data.getShort(i+4)&65535);
                i+=10;
                if(size<0 || size>data.limit()-i)break;
                ranges.put(key,new int[]{i,size});
                i+=size;
            }
        }
        /** Contenu de taille fixe, nul s'il manque des octets. */
        byte[] unpack(long key,int size){byte[] out=read(key,size);return out!=null && out.length==size?out:null;}
        /** Contenu de taille variable, jusqu'à `size` octets. */
        byte[] read(long key,int size){
            int[] range=ranges.get(key);
            if(range==null)return null;
            byte[] packed=new byte[range[1]],out=new byte[size];
            ByteBuffer view=data.duplicate();
            view.position(range[0]);view.get(packed);
            Inflater inflater=new Inflater(true);
            try{
                inflater.setInput(packed);
                int n=0;
                while(n<size && !inflater.finished()){int k=inflater.inflate(out,n,size-n);if(k==0)break;n+=k;}
                return n==size?out:Arrays.copyOf(out,n);
            }catch(DataFormatException e){return null;}
            finally{inflater.end();}
        }
    }
    private static final short[] NONE=new short[0];
    private static final byte[] BARE=new byte[0];
    /** Grilles d'altitude, de la plus fidèle à la plus large. */
    private enum Level {
        GROUND(13,.5), IGN13(13,.5), H12(12,1), H11(11,3), IGN10(10,.5), H10(10,6), MAPZEN12(12,1), MAPZEN11(11,1), H9(9,16), MAPZEN9(9,1);
        final int zoom;
        /** Valeur d'une unité, en mètres. */
        final double step;
        Level(int zoom,double step){this.zoom=zoom;this.step=step;}
        /** Grille géographique de l'IGN. Les autres sont en Web Mercator. */
        boolean geographic(){return this==IGN13 || this==IGN10;}
        boolean panorama(){return this==H12 || this==H11 || this==H10 || this==H9;}
    }
    private static final Level[] LEVELS=Level.values(), PANORAMA={Level.H12,Level.H11,Level.H10,Level.H9};
    private static final class Tile {
        final long key;
        final short[] grid;
        /** Parts de forêt puis eau, ville et glacier, deux bits par point. */
        final byte[] land;
        Tile(long key,short[] grid,byte[] land){this.key=key;this.grid=grid;this.land=land;}
    }
    static long key(int z,int x,int y){return ((long)z<<40)|((long)x<<20)|y;}

    /** Archives embarquées, ouvertes une seule fois. */
    static final class Atlas {
        final Archive france,europe,ground,woods,houses,horizon;
        Atlas(Archive france,Archive europe,Archive ground,Archive woods,Archive houses,Archive horizon){this.france=france;this.europe=europe;this.ground=ground;this.woods=woods;this.houses=houses;this.horizon=horizon;}
    }
    private final Atlas atlas;
    private final Map<Long,Tile> heights=new ConcurrentHashMap<>();
    // Dernière tuile lue par niveau : les points voisins évitent le dictionnaire.
    private final Tile[] recent=new Tile[LEVELS.length];
    private final Map<Long,byte[]> masks=new ConcurrentHashMap<>();
    final double latitude,longitude,scale;
    /** Hors des données embarquées, sol déduit du seul profil de la piste. */
    Slope alone;

    Relief(Atlas atlas,double lat,double lon){
        this.atlas=atlas;latitude=lat;longitude=lon;
        scale=111320*Math.cos(lat*Math.PI/180);
    }
    private Tile load(Level level,long key,int x,int y){
        long place=key(level.zoom,x,y);
        if(level.panorama()){
            byte[] raw=atlas.horizon.unpack(place,163840);
            if(raw==null)return new Tile(key,NONE,BARE);
            short[] grid=new short[65536];
            for(int i=0;i<65536;i++){
                int z=(raw[i]&255)+256*(raw[65536+i]&255);
                int left=(i&255)>0?grid[i-1]:0, up=i>255?grid[i-256]:0, corner=(i&255)>0 && i>255?grid[i-257]:0;
                grid[i]=(short)(((z>>1)^-(z&1))+left+up-corner);
            }
            return new Tile(key,grid,Arrays.copyOfRange(raw,131072,163840));
        }
        byte[] raw=(level==Level.GROUND?atlas.ground:level.geographic()?atlas.france:atlas.europe).unpack(place,131072);
        if(raw==null)return new Tile(key,NONE,BARE);
        short[] grid=new short[65536];
        ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(grid);
        for(int i=0;i<65536;i++)if((i&255)!=0)grid[i]+=grid[i-1];
        return new Tile(key,grid,BARE);
    }
    private Tile tile(Level level,int x,int y){
        long key=key(100+level.ordinal(),x>>8,y>>8);
        Tile t=recent[level.ordinal()];
        if(t!=null && t.key==key)return t;
        t=heights.get(key);
        if(t==null)t=heights.computeIfAbsent(key,k->load(level,k,x>>8,y>>8));
        recent[level.ordinal()]=t;
        return t;
    }
    private double sample(Level level,int x,int y){
        short[] grid=tile(level,x,y).grid;
        return grid==NONE?0:grid[(y&255)*256+(x&255)]*level.step;
    }
    private static double asinh(double v){return Math.log(v+Math.sqrt(v*v+1));}
    /** NaN hors couverture. */
    double height(double east,double south){
        if(alone!=null){
            double best=Double.POSITIVE_INFINITY;
            int k=0;
            for(int i=0;i<alone.east.length;i++){
                double d=Math.hypot(alone.east[i]-east,-alone.north[i]-south);
                if(d<best){best=d;k=i;}
            }
            return alone.altitude[k]+Math.min(140,best*.05);
        }
        double lat=latitude-south/110540, lon=longitude+east/scale;
        double mercator=1-asinh(Math.tan(lat*Math.PI/180))/Math.PI;
        for(Level level:LEVELS){
            double factor=(double)(256<<level.zoom)/(level.geographic()?180:360);
            double x=(lon+180)*factor-.5, y=(level.geographic()?90-lat:mercator*180)*factor-.5;
            int u=(int)x,v=(int)y;
            double a=sample(level,u,v);
            if(a<=0)continue;
            double b=sample(level,u+1,v),c=sample(level,u,v+1),d=sample(level,u+1,v+1);
            if(Math.min(b,Math.min(c,d))<=0)continue;
            double t=x-u,s=y-v;
            return (a+(b-a)*t)*(1-s)+(c+(d-c)*t)*s;
        }
        return Double.NaN;
    }
    /** Parts de forêt, d'eau, de ville et de glacier entre 0 et 1, lissées. Nul si le sol est inconnu. */
    float[] land(double east,double south){
        if(alone!=null)return null;
        double lat=latitude-south/110540, lon=longitude+east/scale;
        double mercator=1-asinh(Math.tan(lat*Math.PI/180))/Math.PI;
        next:for(Level level:PANORAMA){
            double factor=(double)(256<<level.zoom)/360, x=(lon+180)*factor-.5, y=mercator*180*factor-.5;
            int u=(int)x,v=(int)y;
            float t=(float)(x-u),s=(float)(y-v);
            float[] out=new float[4];
            for(int j=0;j<2;j++)for(int i=0;i<2;i++){
                Tile tile=tile(level,u+i,v+j);
                int k=((v+j)&255)*256+((u+i)&255), shift=2*(k&3);
                if(tile.grid==NONE || tile.grid[k]<=0)continue next;
                float weight=(i==0?1-t:t)*(j==0?1-s:s);
                out[0]+=weight*((tile.land[k>>2]>>shift)&3)/3;
                int kind=(tile.land[16384+(k>>2)]>>shift)&3;
                if(kind>0)out[kind]+=weight;
            }
            return out;
        }
        return null;
    }
    boolean forest(double east,double south){return cover(east,south)==1;}
    /** Vrai si la forêt réelle est connue ici. Sinon, le décor l'imagine. */
    boolean surveyed(double east,double south){return cover(east,south)>=0;}
    /** 1 forêt, 0 terrain nu, -1 inconnu. */
    int cover(double east,double south){
        double lat=(latitude-south/110540)*Math.PI/180;
        int x=(int)((longitude+east/scale+180)*4194304/360), y=(int)((1-asinh(Math.tan(lat))/Math.PI)*2097152);
        long key=key(14,x>>8,y>>8);
        byte[] mask=masks.get(key);
        if(mask==null){
            mask=atlas.france.unpack(key,8192);
            if(mask==null)mask=atlas.woods.unpack(key,8192);
            if(mask==null)mask=BARE;
            masks.put(key,mask);
        }
        if(mask==BARE)return -1;
        int bit=(y&255)*256+(x&255);
        return (mask[bit>>3]&(128>>(bit&7)))!=0?1:0;
    }
    /** Bâtiments réels : est, sud, longueur, largeur, angle, hauteur (0 si inconnue). */
    List<float[]> buildings(double lowX,double lowZ,double highX,double highZ){
        List<float[]> out=new ArrayList<>();
        double[] a=tile(lowX,lowZ),b=tile(highX,highZ);
        for(int x=(int)a[0];x<=Math.max((int)a[0],(int)b[0]);x++)for(int y=(int)a[1];y<=Math.max((int)a[1],(int)b[1]);y++){
            byte[] raw=atlas.houses.read(key(14,x,y),1<<17);
            if(raw==null)continue;
            for(int i=0;i+8<=raw.length;i+=8){
                double u=x+((raw[i]&255)+256*(raw[i+1]&255)+.5)/65536, v=y+((raw[i+2]&255)+256*(raw[i+3]&255)+.5)/65536;
                double east=(u/16384*360-180-longitude)*scale;
                double south=(latitude-Math.atan(Math.sinh(Math.PI*(1-v/8192)))*180/Math.PI)*110540;
                if(east>lowX && east<highX && south>lowZ && south<highZ)
                    out.add(new float[]{(float)east,(float)south,(raw[i+4]&255)/2f,(raw[i+5]&255)/2f,(float)((raw[i+6]&255)/256f*Math.PI),(raw[i+7]&255)/4f});
            }
        }
        return out;
    }
    private double[] tile(double east,double south){
        double lat=(latitude-south/110540)*Math.PI/180;
        return new double[]{(longitude+east/scale+180)/360*16384,(1-asinh(Math.tan(lat))/Math.PI)*8192};
    }
    /** Axe lissé partagé par le maillage, la caméra et les skis. */
    float[] centers(Slope c,double base){
        int count=Math.max(10,(int)Math.ceil(c.length/3));
        float[] raw=new float[3*count+3],out=new float[3*count+3];
        for(int i=0;i<=count;i++){
            double d=i*c.length/count;
            double[] p=c.point(d),a=c.point(d-6),b=c.point(d+6);
            double x=(a[0]+2*p[0]+b[0])/4, z=-(a[1]+2*p[1]+b[1])/4;
            double ground=height(x,z);
            if(Double.isNaN(ground))ground=p[2];
            int k=c.index(d);
            double gap=Math.max(0,Math.min(d-c.distance[k],c.distance[Math.min(k+1,c.distance.length-1)]-d));
            double trust=c.named?Math.max(0,Math.min(1,(13-gap)/10)):.7;
            double altitude=c.profiled || alone!=null?p[2]:Math.abs(ground-p[2])<15?ground+(p[2]-ground)*trust:ground;
            raw[3*i]=(float)x;raw[3*i+1]=(float)(altitude-base);raw[3*i+2]=(float)z;
        }
        for(int i=0;i<=count;i++)for(int k=0;k<3;k++)
            out[3*i+k]=(raw[3*Math.max(0,i-1)+k]+raw[3*i+k]*2+raw[3*Math.min(count,i+1)+k])/4;
        return out;
    }
    static float[] sun(float azimuth,float elevation){
        double az=azimuth*Math.PI/180,el=elevation*Math.PI/180;
        return new float[]{(float)(Math.sin(az)*Math.cos(el)),(float)Math.sin(el),(float)(-Math.cos(az)*Math.cos(el))};
    }
    static final float[] MORNING=sun(146,10), EVENING=sun(223,7);
    /** Ombre portée du relief sur un point de la piste, de 0 à 1. */
    float visibility(float[] sun,double px,double py,double pz,double base){
        double horizontal=Math.hypot(sun[0],sun[2]),tangent=sun[1]/horizontal,distance=24,horizon=-1;
        while(distance<11000){
            double h=height(px+distance*sun[0]/horizontal,pz+distance*sun[2]/horizontal);
            if(!Double.isNaN(h)){
                horizon=Math.max(horizon,(h-base-py-1.6)/distance);
                if(horizon>tangent+.03)return 0;
            }
            distance+=Math.min(135,Math.max(12,distance*.095));
        }
        float u=(float)Math.max(0,Math.min(1,.5+(tangent-horizon)/.055));
        return u*u*(3-2*u);
    }
}
