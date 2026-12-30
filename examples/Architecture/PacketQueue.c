// Fixed single-video fixture. Run with assertions enabled, see chapter 46.
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#ifdef NDEBUG
#error Keep assertions enabled for this fixture
#endif

enum { CAP = 4 };
typedef struct { AVPacket *pkt; int epoch; } Entry;
typedef struct {
    Entry slots[CAP];
    int start, count, bytes, peak;
} Ring;

static void check(int result) {
    if (result < 0) {
        char error[128];
        av_strerror(result, error, sizeof(error));
        fprintf(stderr, "%s\n", error);
        exit(1);
    }
}

static void push(Ring *q, AVPacket *src, int epoch) {
    assert(q->count < CAP && src->buf);
    Entry *e = &q->slots[(q->start + q->count) % CAP];
    assert(!e->pkt->buf);
    e->epoch = epoch;
    q->bytes += src->size;
    if (q->peak < q->bytes) q->peak = q->bytes;
    av_packet_move_ref(e->pkt, src);
    assert(!src->buf && src->size == 0);
    q->count++;
}

static void pop(Ring *q) {
    assert(q->count > 0);
    AVPacket *p = q->slots[q->start].pkt;
    q->bytes -= p->size;
    av_packet_unref(p);
    q->start = (q->start + 1) % CAP;
    q->count--;
}

static int receive(AVCodecContext *decoder, AVFrame *frame, int *frames) {
    for (;;) {
        int ret = avcodec_receive_frame(decoder, frame);
        if (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF) return ret;
        check(ret);
        assert(frame->pts == *frames * 512LL);
        (*frames)++;
        av_frame_unref(frame);
    }
}

int main(int argc, char **argv) {
    assert(argc == 2);
    AVFormatContext *fmt = NULL;
    check(avformat_open_input(&fmt, argv[1], NULL, NULL));
    check(avformat_find_stream_info(fmt, NULL));
    assert(fmt->nb_streams == 1);
    AVStream *video = fmt->streams[0];
    assert(video->codecpar->codec_id == AV_CODEC_ID_H264);
    const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_H264);
    assert(codec);
    AVCodecContext *decoder = avcodec_alloc_context3(codec);
    assert(decoder);
    check(avcodec_parameters_to_context(decoder, video->codecpar));
    decoder->thread_count = 1;
    check(avcodec_open2(decoder, codec, NULL));
    AVPacket *src = av_packet_alloc();
    AVFrame *frame = av_frame_alloc();
    Ring q = {0};
    assert(src && frame);
    for (int i = 0; i < CAP; ++i) {
        q.slots[i].pkt = av_packet_alloc();
        assert(q.slots[i].pkt);
    }
    int epoch = 1, eof = 0, sent = 0, frames = 0, blocked = 0;
    while (!eof || q.count) {
        while (!eof && q.count < CAP) {
            int ret = av_read_frame(fmt, src);
            if (ret == AVERROR_EOF) { eof = 1; break; }
            check(ret);
            push(&q, src, epoch);
        }
        if (!q.count) break;
        Entry *head = &q.slots[q.start];
        assert(head->epoch == epoch);
        int ret = avcodec_send_packet(decoder, head->pkt);
        if (ret == AVERROR(EAGAIN)) {
            int before = frames;
            assert(receive(decoder, frame, &frames) == AVERROR(EAGAIN));
            assert(frames > before);
            blocked++;
            continue;  // retry the same queue entry
        }
        check(ret);
        pop(&q);
        sent++;
        if (sent == 12 && epoch == 1) {
            epoch++;
            assert(q.count == 3 && q.slots[q.start].epoch != epoch);
            printf("seek: discard %d queued packets, %d bytes\n", q.count, q.bytes);
            while (q.count) pop(&q);
            check(avformat_seek_file(fmt, 0, INT64_MIN, 0, 0, 0));
            avcodec_flush_buffers(decoder);
            sent = frames = blocked = eof = q.peak = 0;
        }
    }
    assert(receive(decoder, frame, &frames) == AVERROR(EAGAIN));
    int before = frames;
    check(avcodec_send_packet(decoder, NULL));
    assert(receive(decoder, frame, &frames) == AVERROR_EOF);
    printf("sent=%d backpressure=%d peakBytes=%d beforeDrain=%d afterDrain=%d\n",
           sent, blocked, q.peak, before, frames);
    assert(epoch == 2 && sent == 225 && frames == 225 && before < frames && blocked > 0);
    assert(q.count == 0 && q.bytes == 0);
    for (int i = 0; i < CAP; ++i) av_packet_free(&q.slots[i].pkt);
    av_packet_free(&src);
    av_frame_free(&frame);
    avcodec_free_context(&decoder);
    avformat_close_input(&fmt);
}
