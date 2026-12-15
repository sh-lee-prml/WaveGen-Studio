#define wWinMain unused_studio_entry
#include "../native/studio_main.cpp"
#undef wWinMain
using studio::Json;
static void check(bool value,const char* message){if(!value)throw std::runtime_error(message);}
int main(int argc,char** argv){
    try{
        check(argc==2,"Pass repository root");const fs::path root=fs::absolute(path_from_utf8(argv[1]));
        const std::string sentence=u8"你好，欢迎使用 WaveGen。";
        std::string paragraph;
        for(int i=0;i<20;++i)paragraph+=sentence;
        auto chunks=wavegen_resident::ResidentEngine::split_text(4*SAMPLE_RATE,u8"这是一段中文录音。",paragraph,1);
        std::string joined;
        check(chunks.size()>1,"Mandarin paragraph must be divided into segments");
        for(const auto& part:chunks) {
            check(!tokenize_characters(part).empty()&&part.size()%sentence.size()==0,"Mandarin sentence boundary was lost");
            joined+=part;
        }
        check(joined==paragraph,"Long mixed-language input lost text");
        check(wavegen_asr::script_language(sentence)=="zh","Expected Han script");
        std::vector<float> tone(SAMPLE_RATE);
        for(int k=0;k<SAMPLE_RATE;++k)tone[k]=float(std::sin(2*PI*400*k/SAMPLE_RATE)*0.25);
        const auto features=wavegen_asr::Features{}(tone);
        check(features.size()==100*128,"Unexpected 16 kHz ASR frame count");
        check(std::all_of(features.begin(),features.end(),[](float x){return std::isfinite(x);}),"Invalid ASR features");
        check(!wavegen_asr::available(root/"test-output"/"missing-asr"),"Missing ASR reported as installed");
        studio::Config config;config.executable_dir=root;config.data_dir=root/"test-output"/("s-"+studio::random_id(4));
        studio::Store store(config);Json warnings=Json::array();auto initial=store.list_voices(warnings);
        const auto catalog=studio::read_json(root/"presets/catalog.json").at("voices");
        if(initial.size()!=catalog.size()||!warnings.empty())std::cerr<<warnings.dump()<<" voices="<<initial.size()<<'\n';
        check(catalog.size()==5&&initial.size()==catalog.size()&&warnings.empty(),"Fresh installation must import all five release presets");
        for(const auto& preset:catalog)check(store.get_voice(preset.at("id")).at("reference_text")==preset.at("reference_text"),"Preset transcript differs from its catalog entry");
        for(const auto& voice:initial)check(!voice.contains("character_effect")&&!voice.value("builtin",false),"Unexpected legacy/example profile");
        const std::string id=initial[0].at("id");auto saved=store.get_voice(id);const auto audio=studio::read_text(config.data_dir/"voices"/saved.at("audio_file").get<std::string>());
        store.save_voice(id,"My retained voice",saved.at("reference_text"),std::nullopt,std::nullopt,Json::object());
        studio::Store reopened(config);check(reopened.get_voice(id).at("name")=="My retained voice","Restart overwrote user edits");
        check(initial[0].at("revision")==studio::Store::revision(saved)&&
              initial[0].at("revision")!=studio::Store::revision(reopened.get_voice(id)),"Voice revisions must detect profile changes");
        reopened.delete_voice(id);bool missing=false;try{reopened.get_voice(id);}catch(const studio::HttpError& e){missing=e.code==404;}check(missing,"Trash did not hide voice");
        studio::Store again(config);Json trash_warnings=Json::array();check(again.list_voices(trash_warnings).size()==initial.size()-1,"Restart resurrected a trashed preset");
        again.restore_voice(id);check(again.get_voice(id).at("name")=="My retained voice","Restore lost edited name");
        check(studio::read_text(config.data_dir/"voices"/saved.at("audio_file").get<std::string>())==audio,"Reference bytes changed");
        bool rejected=false;try{again.save_voice(id,"Bad",saved.at("reference_text"),std::string("not a WAV"),std::nullopt,Json::object());}catch(...){rejected=true;}
        check(rejected&&again.get_voice(id).at("name")=="My retained voice","Invalid audio write did not roll back");
        check(studio::read_json(root/"version.json").at("version")==WAVEGEN_STUDIO_VERSION,"Generated version differs from release");
        const auto waveform=config.data_dir/"peaks.wav";
        write_wav(waveform,{0,0,0});
        check(studio::waveform_peaks(waveform)==std::vector<float>({0,0,0}),"Silent waveform must stay finite");
        std::vector<float> signal(32193,0);
        signal.front()=-0.25f;signal[8192]=0.5f;signal.back()=-0.125f;
        write_wav(waveform,signal);
        const auto peaks=studio::waveform_peaks(waveform);
        check(peaks.size()==800&&peaks[203]==1&&std::abs(peaks.front()-0.5f)<0.001f&&
              std::abs(peaks.back()-0.25f)<0.001f,"Waveform lost boundary samples");
        studio::SectionPreview stream;std::string section;
        stream.start("one");stream.append("one",signal.data(),8192);
        check(stream.read("one",0,section)==200&&section==studio::read_text(waveform).substr(44,8192*2),"PCM preview differs from WAV");
        check(stream.read("one",0,section)==409,"Duplicate cursor replayed audio");
        stream.append("one",signal.data(),512);stream.finish("one",true);
        check(stream.read("one",1,section)==410,"Cancelled preview should discard queued PCM");
        stream.start("new");stream.append("one",signal.data(),512);stream.finish("new",false);
        check(stream.read("new",0,section)==410,"An earlier producer contaminated the next request");
        studio::AudioReview review;
        std::vector<int16_t> pcm(5*SAMPLE_RATE,3400);
        std::fill(pcm.begin()+SAMPLE_RATE,pcm.begin()+SAMPLE_RATE*3,0);
        std::fill(pcm.begin()+SAMPLE_RATE*3,pcm.begin()+SAMPLE_RATE*4,120);
        std::fill(pcm.begin()+SAMPLE_RATE*4-6,pcm.begin()+SAMPLE_RATE*4+5,32767);
        std::fill(pcm.begin()+SAMPLE_RATE*4+4800,pcm.begin()+SAMPLE_RATE*4+4810,32767);
        review.push(pcm.data(),SAMPLE_RATE*4);
        review.push(pcm.data()+SAMPLE_RATE*4,SAMPLE_RATE);
        auto flags=review.report();
        check(flags.at("count")==3&&flags["markers"][0]["kind"]=="silence"&&flags["markers"][1]["kind"]=="quiet"&&
              flags["markers"][2]["kind"]=="clip","Signal review should find silence, low level and clipping across buffers");
        studio::AudioReview clean;studio::waveform_peaks(waveform,&clean);
        check(clean.report().at("count")==0,"Short natural pauses should not be flagged");
        std::cout<<"Passed public Store checks: starter presets, transcripts, edit/reopen, trash/restart/restore, immutable reference, invalid-write rollback. No GPU.\n";return 0;
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
