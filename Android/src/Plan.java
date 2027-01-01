package fr.jgrosjean.skiomigo;

import android.graphics.*;
import java.nio.ByteBuffer;
import org.json.*;

/** Plan du domaine autour de la piste : relief ombré, forêts, lacs, autres pistes et remontées.
 *  Dessiné une seule fois par descente, nord en haut. Portage d'InsetMap. */
final class Plan {
    static final int WIDTH=104, HEIGHT=132, DENSITY=3;
    /** Centre en mètres depuis le départ, puis points par mètre. */
    final double east,north,scale;
    final byte[] pixels=new byte[WIDTH*HEIGHT*DENSITY*DENSITY*4];

    Plan(Slope course,Relief dem,JSONArray lifts,JSONArray runs)throws JSONException{
        double left=Double.POSITIVE_INFINITY,right=-left,bottom=left,top=-left;
        for(double v:course.east){left=Math.min(left,v);right=Math.max(right,v);}
        for(double v:course.north){bottom=Math.min(bottom,v);top=Math.max(top,v);}
        // Un tiers de domaine autour du tracé, et au moins 900 m de large.
        scale=Math.min(Math.min(WIDTH*.68/Math.max(1,right-left),HEIGHT*.68/Math.max(1,top-bottom)),WIDTH/900.);
        east=(left+right)/2;north=(bottom+top)/2;
        Bitmap image=Bitmap.createBitmap(WIDTH*DENSITY,HEIGHT*DENSITY,Bitmap.Config.ARGB_8888);
        Canvas canvas=new Canvas(image);
        canvas.scale(DENSITY,DENSITY);
        // Coins arrondis, puis liseré blanc.
        Path frame=new Path();
        frame.addRoundRect(0,0,WIDTH,HEIGHT,19,19,Path.Direction.CW);
        Bitmap relief=Bitmap.createBitmap(shade(dem,east,north,scale),WIDTH*2,HEIGHT*2,Bitmap.Config.ARGB_8888);
        BitmapShader texture=new BitmapShader(relief,Shader.TileMode.CLAMP,Shader.TileMode.CLAMP);
        Matrix half=new Matrix();
        half.setScale(.5f,.5f);
        texture.setLocalMatrix(half);
        Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG);
        paint.setShader(texture);
        canvas.drawPath(frame,paint);
        // Les traits restent dans le plan sans créneler ses coins.
        paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeJoin(Paint.Join.ROUND);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.SRC_ATOP));
        for(int i=0;lifts!=null && i<lifts.length();i++)
            stroke(canvas,paint,line(course,lifts.getJSONObject(i).getJSONArray("c")),.9f,0xd9212940);
        for(int i=0;runs!=null && i<runs.length();i++){
            JSONObject run=runs.getJSONObject(i);
            stroke(canvas,paint,line(course,run.getJSONArray("c")),1.5f,ink(run.optString("d"))&0xffffff|0xb8000000);
        }
        // La piste choisie, liserée de blanc.
        Path route=new Path();
        for(int i=0;i<course.east.length;i++)add(route,i==0,course.east[i],course.north[i]);
        stroke(canvas,paint,route,7.2f,0x40000000);
        stroke(canvas,paint,route,5.8f,0xffffffff);
        stroke(canvas,paint,route,3.4f,ink(course.difficulty));
        stroke(canvas,paint,frame,3.4f,0xbfffffff);
        image.copyPixelsToBuffer(ByteBuffer.wrap(pixels));
        // Godot attend des couleurs non multipliées par l'opacité.
        for(int i=0;i<pixels.length;i+=4){
            int a=pixels[i+3]&255;
            if(a>0 && a<255)for(int k=0;k<3;k++)pixels[i+k]=(byte)Math.min(255,(pixels[i+k]&255)*255/a);
        }
        image.recycle();relief.recycle();
    }
    private void add(Path path,boolean first,double e,double n){
        float x=(float)(WIDTH/2.+(e-east)*scale),y=(float)(HEIGHT/2.-(n-north)*scale);
        if(first)path.moveTo(x,y);else path.lineTo(x,y);
    }
    private Path line(Slope course,JSONArray c)throws JSONException{
        double lat=course.track[0],lon=course.track[1],meter=111320*Math.cos(lat*Math.PI/180);
        Path path=new Path();
        for(int i=0;i+1<c.length();i+=2)add(path,i==0,(c.getDouble(i+1)-lon)*meter,(c.getDouble(i)-lat)*110540);
        return path;
    }
    private static void stroke(Canvas canvas,Paint paint,Path path,float width,int color){
        paint.setStrokeWidth(width);paint.setColor(color);
        canvas.drawPath(path,paint);
    }
    private static int ink(String difficulty){
        switch(difficulty){
            case "novice":return 0xff009c42;
            case "easy":return 0xff0352db;
            case "intermediate":return 0xffe60612;
            case "advanced":return 0xff121212;
            default:return 0xff6b6b6b;
        }
    }
    /** Ombrage du relief, éclairé du nord-ouest comme sur les cartes. */
    private static int[] shade(Relief dem,double east,double north,double scale){
        int w=WIDTH*2,h=HEIGHT*2;
        double step=.5/scale;
        double[] heights=new double[(w+2)*(h+2)];
        for(int j=0;j<h+2;j++)for(int i=0;i<w+2;i++)
            heights[j*(w+2)+i]=dem.height(east+(i-.5-w/2.)*step,-(north-(j-.5-h/2.)*step));
        int[] out=new int[w*h];
        for(int j=0;j<h;j++)for(int i=0;i<w;i++){
            int k=(j+1)*(w+2)+i+1;
            double dx=(heights[k+1]-heights[k-1])/(2*step),dz=(heights[k+w+2]-heights[k-w-2])/(2*step);
            out[j*w+i]=0xffe6f0fa;
            if(Double.isNaN(dx+dz))continue;
            // Normale (-dx, 1, -dz), lumière du nord-ouest à 45°.
            double light=Math.max(0,(dx*.5+dz*.5+.7071)/Math.sqrt(1+dx*dx+dz*dz));
            float shade=(float)(.52+.48*Math.min(1,light/.78));
            float[] land=dem.land(east+(i+.5-w/2.)*step,-(north-(j+.5-h/2.)*step));
            if(land==null)land=new float[4];
            out[j*w+i]=0xff000000|tone(.95f,.40f,.42f,land,shade*.97f)<<16|tone(.975f,.58f,.62f,land,shade*.985f)<<8|tone(1,.52f,.85f,land,Math.min(1,shade*1.05f));
        }
        return out;
    }
    private static int tone(float snow,float forest,float water,float[] land,float shade){
        float c=snow+(forest-snow)*land[0];
        c+=(water-c)*land[1];
        return Math.max(0,Math.min(255,(int)(c*shade*255)));
    }
}
