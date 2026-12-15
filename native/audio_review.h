#pragma once
#include <deque>
#include <condition_variable>
#include <mutex>

// File-free, per-request preview. A slow or absent listener must never block
// synthesis. Only the most recent opted-in job has an in-memory PCM stream.
namespace studio {
inline std::string encode_pcm16(const float* data,size_t count) {
    std::string pcm(count*2,'\0');
    for(size_t i=0;i<count;++i) {
        require(std::isfinite(data[i]),"Generated audio contains nonfinite samples");
        const int value=std::clamp(int(std::lrint(double(data[i])*32768.0)),-32768,32767);
        pcm[2*i]=char(value&255);pcm[2*i+1]=char((uint16_t(value)>>8)&255);
    }
    return pcm;
}

class SectionPreview {
    std::mutex mutex_;
    std::condition_variable changed_;
    std::string id_;
    std::deque<std::string> parts_;
    size_t next_=0,bytes_=0;
    bool ended_=true;
    Clock::time_point touched_{};
    void clear() {
        id_.clear();parts_.clear();next_=bytes_=0;ended_=true;
    }
public:
    void start(const std::string& id) {
        std::lock_guard<std::mutex> lock(mutex_);
        clear();id_=id;ended_=id.empty();touched_=Clock::now();changed_.notify_all();
    }
    void append(const std::string& id,const float* data,size_t count) {
        std::lock_guard<std::mutex> lock(mutex_);
        if(id_!=id||ended_)return;
        // Bound abandoned streams, but allow every supported fixed-duration
        // render (up to 10 minutes) to finish ahead of the listener.
        constexpr size_t max_bytes=size_t(600)*SAMPLE_RATE*sizeof(int16_t);
        if(count>size_t(SAMPLE_RATE*31)||bytes_+count*2>max_bytes) {
            clear();changed_.notify_all();return;
        }
        auto pcm=encode_pcm16(data,count);
        bytes_+=pcm.size();parts_.push_back(std::move(pcm));touched_=Clock::now();changed_.notify_all();
    }
    void finish(const std::string& id,bool discard) {
        std::lock_guard<std::mutex> lock(mutex_);
        if(id_!=id)return;
        if(discard)clear();
        ended_=true;changed_.notify_all();
    }
    void expire() {
        std::lock_guard<std::mutex> lock(mutex_);
        if(!id_.empty()&&Clock::now()-touched_>std::chrono::minutes(2)){clear();changed_.notify_all();}
    }
    // 204 = not ready yet, 410 = ended / cancelled / replaced, 409 = stale cursor.
    int read(const std::string& id,size_t index,std::string& pcm) {
        std::unique_lock<std::mutex> lock(mutex_);
        if(id_!=id)return 410;
        if(next_!=index)return 409;
        changed_.wait_for(lock,std::chrono::milliseconds(850),[&]{
            return id!=id_||ended_||!parts_.empty()||next_!=index;
        });
        if(id_!=id)return 410;
        if(next_!=index)return 409;
        if(parts_.empty())return ended_?410:204;
        pcm=std::move(parts_.front());bytes_-=pcm.size();parts_.pop_front();++next_;
        touched_=Clock::now();return 200;
    }
};

// Advisory signal checks made during the existing bounded waveform read.
// Measure the original PCM before normalization of the display peaks.
class AudioReview {
    static constexpr size_t hop=SAMPLE_RATE/20;
    struct Frame {float db;bool clipped;};
    std::vector<Frame> frames_;
    size_t samples_=0,used_=0,hot_=0,saturated_=0;
    double squares_=0;
    bool clipped_=false;
    void flush() {
        if(!used_)return;
        const double power=squares_/used_/(32768.0*32768.0);
        frames_.push_back({float(10*std::log10(std::max(1.e-12,power))),clipped_||saturated_>=24});
        used_=saturated_=0;squares_=0;clipped_=false;
    }
public:
    void push(const int16_t* pcm,size_t count) {
        for(size_t i=0;i<count;++i) {
            const int sample=pcm[i];
            hot_=sample==32767||sample==-32768?hot_+1:0;
            // Group actual flat tops, ignoring the occasional full-scale peak.
            // Ten consecutive or 24 total rail samples in a 50 ms window.
            if(hot_)++saturated_;
            clipped_|=hot_>=10;
            squares_+=double(sample)*sample;
            if(++used_==hop)flush();
        }
        samples_+=count;
    }
    nlohmann::json report() {
        flush();
        using Json=nlohmann::json;
        Json marks=Json::array();
        std::vector<float> levels;
        for(auto f:frames_)if(f.db>-52)levels.push_back(f.db);
        float center=-52;
        if(!levels.empty()) {
            const auto mid=levels.begin()+levels.size()/2;
            std::nth_element(levels.begin(),mid,levels.end());center=*mid;
        }
        const auto seconds=[&](size_t i){return double(std::min(i*hop,samples_))/SAMPLE_RATE;};
        size_t total=0;
        const auto ranges=[&](const char* kind,double min_length,auto matches,size_t gap=0) {
            for(size_t i=0;i<frames_.size();) {
                if(!matches(frames_[i])){++i;continue;}
                size_t first=i++;
                for(;;){
                    while(i<frames_.size()&&matches(frames_[i]))++i;
                    size_t next=i;
                    while(next<frames_.size()&&next-i<=gap&&!matches(frames_[next]))++next;
                    if(next==frames_.size()||next-i>gap)break;
                    i=next;
                }
                const auto a=seconds(first),b=seconds(i);
                if(b-a+1e-6<min_length)continue;
                if(++total<=64)marks.push_back({{"kind",kind},{"start",a},{"end",b}});
            }
        };
        ranges("clip",0,[](Frame f){return f.clipped;},12); // group bursts within 600 ms
        ranges("silence",levels.empty()?0:1.2,[](Frame f){return f.db<=-52;});
        ranges("quiet",0.65,[&](Frame f){return f.db>-52&&(f.db<center-16||center<-37);});
        ranges("loud",0.45,[&](Frame f){return !f.clipped&&f.db>center+15;});
        std::sort(marks.begin(),marks.end(),[](const Json& a,const Json& b){return a.at("start")<b.at("start");});
        return {{"markers",marks},{"count",total}};
    }
};
} // namespace studio
