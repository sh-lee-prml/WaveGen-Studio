#pragma once
// Local, single-clip ASR. Only the selected reference enters this frontend.
// Cohere Transcribe 2 Nano, ONNX Community Q4, verbatim + automatic language.
namespace wavegen_asr {
using Json = nlohmann::json;
inline bool available(const fs::path& root) {
    std::error_code ec;
    for(const char* name:{"encoder_model_q4.onnx","encoder_model_q4.onnx_data",
          "decoder_model_merged_q4.onnx","decoder_model_merged_q4.onnx_data","tokenizer.json"})
        if(!fs::is_regular_file(root/name,ec))return false;
    return true;
}

// 24 kHz -> 16 kHz. The 3:2 ratio only needs two windowed sinc phases.
inline std::vector<float> resample(const std::vector<float>& pcm) {
    constexpr int radius=32;
    double taps[2][2*radius]{};
    for(int p=0;p<2;++p) {
        double sum=0;
        for(int k=1-radius;k<=radius;++k) {
            const double x=k-0.5*p,a=PI*x*0.64;
            const double tap=(a==0?1:std::sin(a)/a)*(0.5+0.5*std::cos(PI*x/radius));
            taps[p][k+radius-1]=tap;sum+=tap;
        }
        for(double& tap:taps[p])tap/=sum;
    }
    std::vector<float> out(pcm.size()*2/3);
    for(int i=0;i<int(out.size());++i) {
        const int mid=3*i/2;
        const double* phase=taps[i%2];
        double sum=0;
        for(int k=std::max(1-radius,-mid);k<=std::min(radius,int(pcm.size())-1-mid);++k)
            sum+=pcm[mid+k]*phase[k+radius-1];
        out[i]=float(sum);
    }
    return out;
}

class Features {
    using Complex=std::complex<float>;
    std::array<Complex,256> roots;
    std::array<int,512> reversed{};
    std::array<float,400> window;
    std::array<std::vector<std::pair<int,float>>,128> filters;
public:
    Features() {
        for(int i=0;i<256;++i)roots[i]=std::polar(1.f,float(-2*PI*i/512));
        for(int i=1;i<512;++i)reversed[i]=(reversed[i/2]>>1)|((i&1)<<8);
        for(int i=0;i<400;++i)window[i]=float(0.5-0.5*std::cos(2*PI*i/399));
        // Slaney mel scale, area-normalized triangular filters up to 8 kHz.
        std::array<double,130> edges;
        double step=std::log(6.4)/27,top=15+std::log(8.)/step;
        for(int i=0;i<130;++i) {
            const double m=i*top/129;
            edges[i]=m<=15?m*1000/15:1000*std::exp((m-15)*step);
        }
        for(int m=0;m<128;++m)for(int k=0;k<=256;++k) {
            const double f=k*16000./512,a=edges[m],b=edges[m+1],c=edges[m+2];
            const double value=std::min((f-a)/(b-a),(c-f)/(c-b));
            if(value>0)filters[m].emplace_back(k,float(2*value/(c-a)));
        }
    }
    std::vector<float> operator()(const std::vector<float>& pcm) const {
        auto audio=resample(pcm);
        const int frames=int(audio.size()/160);
        require(frames>=2&&frames<=3000,"Invalid transcription duration");
        std::mt19937 rng(unsigned(audio.size()));
        std::normal_distribution<float> noise(0,1e-5f);
        for(float& x:audio)x+=noise(rng);
        for(size_t i=audio.size()-1;i>0;--i)audio[i]-=0.97f*audio[i-1];
        std::vector<float> result(frames*128);
        std::array<double,128> sums{},squares{};
        for(int t=0;t<frames;++t) {
            std::array<Complex,512> fft{};
            for(int j=0;j<400;++j) {
                int i=t*160+j-200;
                if(i>=0&&i<int(audio.size()))fft[reversed[56+j]]=audio[i]*window[j];
            }
            for(int half=1;half<512;half*=2)
                for(int i=0;i<512;i+=2*half)for(int j=0;j<half;++j) {
                    Complex a=fft[i+j],b=fft[i+j+half]*roots[j*(256/half)];
                    fft[i+j]=a+b;fft[i+j+half]=a-b;
                }
            std::array<float,257> power;
            for(int k=0;k<=256;++k)power[k]=std::norm(fft[k]);
            for(int m=0;m<128;++m) {
                double value=0;
                for(auto [k,w]:filters[m])value+=power[k]*w;
                double x=std::log(value+0x1p-24);
                result[128*t+m]=float(x);sums[m]+=x;squares[m]+=x*x;
            }
        }
        for(int m=0;m<128;++m) {
            const double mean=sums[m]/frames;
            const double sd=std::sqrt(std::max(0.,(squares[m]-sums[m]*mean)/(frames-1)));
            for(int t=0;t<frames;++t)result[128*t+m]=float((result[128*t+m]-mean)/(sd+1e-5));
        }
        return result;
    }
};

struct Transcript { std::string text,language; };
// The automatic prompt can emit plain text without a language tag. Only
// identify unambiguous Han script here. Latin text is not always English.
inline std::string script_language(const std::string& text) {
    bool han=false;
    for(size_t i=0;i<text.size();) {
        auto c=studio_pinyin::read_utf8(text,i);
        if(studio_pinyin::row(c)[0])han=true;
        if((c>=0x3040&&c<=0x30ff)||(c>=0xac00&&c<=0xd7a3))return {};
    }
    return han?"zh":"";
}
class Transcriber {
    Features features;
    Ort::Env env{ORT_LOGGING_LEVEL_WARNING,"studio_transcription"};
    Ort::MemoryInfo cpu=Ort::MemoryInfo::CreateCpu(OrtArenaAllocator,OrtMemTypeDefault);
    Ort::Session encoder{nullptr},decoder{nullptr};
    std::vector<std::string> pieces,in_names,out_names;
    std::vector<const char*> inputs,outputs;
    static constexpr size_t vocabulary_size=16384;
public:
    explicit Transcriber(const fs::path& root) {
        require(available(root),"Install the transcription pack first");
        std::ifstream input(root/"tokenizer.json",std::ios::binary);
        auto data=Json::parse(input);
        const auto& vocab=data.at("model").at("vocab");
        require(vocab.size()==vocabulary_size&&vocab.at("<|verbatim|>")==221&&vocab.at("<|unklang|>")==21
            &&vocab.at(u8"▁")==13764,"Unexpected transcription vocabulary");
        pieces.resize(vocabulary_size);
        for(auto& [piece,id]:vocab.items()) {
            auto& part=pieces.at(id.get<size_t>());
            part=piece;
            if(id>=255&&id<=510)part=std::string(1,char(id.get<int>()-255));
            else for(size_t pos=0;(pos=part.find(u8"▁",pos))!=std::string::npos;++pos)part.replace(pos,3," ");
        }
        // Reserve GPU memory for synthesis. Sessions and token pieces are reused.
        Ort::SessionOptions options;
        options.SetIntraOpNumThreads(int(std::clamp(std::thread::hardware_concurrency()/2,1u,6u)));
        options.SetInterOpNumThreads(1);
        options.AddConfigEntry("session.intra_op.allow_spinning","0");
        options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
        encoder=Ort::Session(env,(root/"encoder_model_q4.onnx").c_str(),options);
        decoder=Ort::Session(env,(root/"decoder_model_merged_q4.onnx").c_str(),options);
        require(encoder.GetInputCount()==1&&decoder.GetInputCount()==18&&decoder.GetOutputCount()==17,
                "Unexpected transcription model interface");
        in_names={"input_ids","encoder_hidden_states"};out_names={"logits"};
        for(int i=0;i<4;++i)for(auto suffix:{"decoder.key","decoder.value","encoder.key","encoder.value"}) {
            std::string name=std::to_string(i)+"."+suffix;
            in_names.push_back("past_key_values."+name);
            out_names.push_back("present."+name);
        }
        for(auto& name:in_names)inputs.push_back(name.c_str());
        for(auto& name:out_names)outputs.push_back(name.c_str());
    }
    Transcript run(const std::vector<float>& pcm) {
        auto mel=features(pcm);
        int64_t ms[]={1,int64_t(mel.size()/128),128};
        auto feat=Ort::Value::CreateTensor<float>(cpu,mel.data(),mel.size(),ms,3);
        const char* in="input_features";const char* out="last_hidden_state";
        auto encoded=encoder.Run(Ort::RunOptions{nullptr},&in,&feat,1,&out,1);
        std::vector<Ort::Value> args;
        args.emplace_back(nullptr);
        args.push_back(std::move(encoded[0]));
        float empty=0;
        for(int i=0;i<16;++i) {
            int64_t shape[]={1,i%4<2?4:8,0,128};
            args.emplace_back(Ort::Value::CreateTensor<float>(cpu,&empty,0,shape,4));
        }
        // SentencePiece space, start of context/transcript, punctuation, verbatim, detect.
        std::vector<int64_t> ids{13764,7,4,5,221,21};
        Transcript result;
        for(int step=0;step<506;++step) {
            int64_t shape[]={1,int64_t(ids.size())};
            args[0]=Ort::Value::CreateTensor<int64_t>(cpu,ids.data(),ids.size(),shape,2);
            auto decoded=decoder.Run(Ort::RunOptions{nullptr},inputs.data(),args.data(),args.size(),outputs.data(),outputs.size());
            auto count=decoded[0].GetTensorTypeAndShapeInfo().GetElementCount();
            require(count>=vocabulary_size,"Invalid transcription logits");
            auto last=decoded[0].GetTensorData<float>()+count-vocabulary_size;
            int64_t id=std::max_element(last,last+vocabulary_size)-last;
            if(id==1||id==3) {
                auto start=result.text.find_first_not_of(" \n\r\t");
                require(start!=std::string::npos,"No speech recognized. Check the selection or type the transcript.");
                result.text=result.text.substr(start,result.text.find_last_not_of(" \n\r\t")-start+1);
                require(result.text.size()<=4000&&MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,result.text.data(),int(result.text.size()),nullptr,0)>0,"Invalid transcription text");
                if(result.language.empty())result.language=script_language(result.text);
                return result;
            }
            const auto& piece=pieces.at(id);
            if(id>=255)result.text+=piece;
            else if(piece.size()==6&&piece.substr(0,2)=="<|"&&piece.substr(4)=="|>")result.language=piece.substr(2,2);
            ids.assign(1,id);
            for(int i=0;i<16;++i)args[i+2]=std::move(decoded[i+1]);
        }
        throw std::runtime_error("Transcript exceeded the decoding limit. Choose a shorter phrase.");
    }
};
} // namespace wavegen_asr
