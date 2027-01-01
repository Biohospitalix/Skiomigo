package fr.jgrosjean.skiomigo;

import android.graphics.Rect;
import android.media.*;
import java.io.*;
import java.nio.ByteBuffer;

/** Images RGBA vers une vidéo MP4 (H.264), avec l'encodeur de l'appareil. */
final class Film implements Closeable {
    private final MediaCodec codec;
    private final MediaMuxer muxer;
    private final int width,height,fps;
    private final byte[] luma,chroma;
    private int track=-1,count;
    private boolean started;

    Film(File file,int width,int height,int fps,int rate)throws IOException{
        this.width=width;this.height=height;this.fps=fps;
        luma=new byte[width*height];chroma=new byte[width*height/2];
        MediaFormat f=MediaFormat.createVideoFormat("video/avc",width,height);
        f.setInteger(MediaFormat.KEY_COLOR_FORMAT,MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
        f.setInteger(MediaFormat.KEY_BIT_RATE,rate);
        f.setInteger(MediaFormat.KEY_FRAME_RATE,fps);
        f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL,1);
        f.setInteger(MediaFormat.KEY_COLOR_STANDARD,MediaFormat.COLOR_STANDARD_BT709);
        f.setInteger(MediaFormat.KEY_COLOR_RANGE,MediaFormat.COLOR_RANGE_LIMITED);
        f.setInteger(MediaFormat.KEY_COLOR_TRANSFER,MediaFormat.COLOR_TRANSFER_SDR_VIDEO);
        codec=MediaCodec.createEncoderByType("video/avc");
        try{
            codec.configure(f,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE);
            muxer=new MediaMuxer(file.getPath(),MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
            codec.start();
        }catch(RuntimeException | IOException e){codec.release();throw e;}
    }
    /** BT.709, plage limitée. Une couleur pour quatre pixels. */
    private void convert(byte[] rgba){
        for(int y=0,i=0,o=0;y<height;y++)for(int x=0;x<width;x++,i+=4){
            int r=rgba[i]&255,g=rgba[i+1]&255,b=rgba[i+2]&255;
            luma[o++]=(byte)(16+(47*r+157*g+16*b+128>>8));
        }
        for(int y=0,o=0;y<height;y+=2)for(int x=0;x<width;x+=2){
            int i=4*(y*width+x),j=i+4*width;
            int r=(rgba[i]&255)+(rgba[i+4]&255)+(rgba[j]&255)+(rgba[j+4]&255)>>2;
            int g=(rgba[i+1]&255)+(rgba[i+5]&255)+(rgba[j+1]&255)+(rgba[j+5]&255)>>2;
            int b=(rgba[i+2]&255)+(rgba[i+6]&255)+(rgba[j+2]&255)+(rgba[j+6]&255)>>2;
            chroma[o++]=(byte)(128+(-26*r-86*g+112*b+128>>8));
            chroma[o++]=(byte)(128+(112*r-102*g-10*b+128>>8));
        }
    }
    void add(byte[] rgba){
        convert(rgba);
        int i;
        while((i=codec.dequeueInputBuffer(10000))<0)drain(false);
        Image image=codec.getInputImage(i);
        if(image==null)throw new IllegalStateException("Encodeur sans image");
        Rect crop=image.getCropRect();
        Image.Plane[] planes=image.getPlanes();
        for(int p=0;p<3;p++){
            ByteBuffer out=planes[p].getBuffer();
            int row=planes[p].getRowStride(),step=planes[p].getPixelStride(),half=p==0?1:2;
            int base=crop.top/half*row+crop.left/half*step,w=width/half;
            byte[] line=new byte[w*step];
            for(int y=0;y<height/half;y++){
                int at=base+y*row;
                if(p==0 && step==1){out.position(at);out.put(luma,y*width,width);continue;}
                // U et V partagent souvent les mêmes lignes : garder les octets du voisin.
                int room=(w-1)*step+1;
                out.position(at);out.get(line,0,room);
                for(int x=0;x<w;x++)line[x*step]=p==0?luma[y*width+x]:chroma[y*width+2*x+p-1];
                out.position(at);out.put(line,0,room);
            }
        }
        codec.queueInputBuffer(i,0,width*height*3/2,count++*1000000L/fps,0);
        drain(false);
    }
    private void drain(boolean end){
        MediaCodec.BufferInfo info=new MediaCodec.BufferInfo();
        long limit=System.nanoTime()+10_000_000_000L;
        while(true){
            int i=codec.dequeueOutputBuffer(info,end?10000:0);
            if(i==MediaCodec.INFO_TRY_AGAIN_LATER){
                if(!end)return;
                if(System.nanoTime()>limit)throw new IllegalStateException("Encodeur bloqué");
            }else if(i==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED){track=muxer.addTrack(codec.getOutputFormat());muxer.start();started=true;}
            else if(i>=0){
                if(started && info.size>0 && (info.flags&MediaCodec.BUFFER_FLAG_CODEC_CONFIG)==0)muxer.writeSampleData(track,codec.getOutputBuffer(i),info);
                codec.releaseOutputBuffer(i,false);
                if((info.flags&MediaCodec.BUFFER_FLAG_END_OF_STREAM)!=0)return;
            }
        }
    }
    void finish(){
        int i;
        while((i=codec.dequeueInputBuffer(10000))<0)drain(false);
        codec.queueInputBuffer(i,0,0,count*1000000L/fps,MediaCodec.BUFFER_FLAG_END_OF_STREAM);
        drain(true);
        muxer.stop();started=false;
    }
    @Override public void close(){
        codec.release();
        try{muxer.release();}catch(RuntimeException e){/* film interrompu */}
    }
}
