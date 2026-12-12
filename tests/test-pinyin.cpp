#include "../native/pinyin.h"
#include <chrono>
#include <fstream>
#include <iostream>

static void check(const std::string& input, std::vector<std::string> expected) {
    if (tokenize_characters(input) != expected) throw std::runtime_error("Unexpected tokens for "+input);
}

static void rejects(const std::string& text) {
    try { normalize_text(text); }
    catch (const std::runtime_error&) { return; }
    throw std::runtime_error("Accepted unsupported text");
}

int main(int argc, char** argv) {
    check("Hello;world!",{"H","e","l","l","o",","," ","w","o","r","l","d","!"});
    check(u8"“It’s A-B”",{"\"","I","t","'","s"," ","A","-","B","\""});
    check(u8"你好，世界！",{" ","ni2"," ","hao3","，"," ","shi4"," ","jie4","！"});
    check(u8"重庆银行。",{" ","chong2"," ","qing4"," ","yin2"," ","hang2","。"});
    check(u8"听音乐",{" ","ting1"," ","yin1"," ","yue4"});
    check(u8"一宿",{" ","yi4"," ","xiu3"});
    check(u8"一个",{" ","yi2"," ","ge4"});
    check(u8"Hi你好AI",{"H","i"," ","ni2"," ","hao3"," ","A","I"});
    check(u8"ＡＢＣ　１２３",{"A","B","C"," ","1","2","3"});
    rejects(u8"안녕하세요");
    rejects(u8"こんにちは");
    rejects(u8"😀");
    rejects("\xe4\xbd");
    rejects("\xe0\x80\x80");
    rejects("\xed\xa0\x80");
    std::cout<<"Passed native Mandarin, mixed-language, English and malformed-input tests.\n";

    // Optional TSV from a local parity run. No reference audio or text is bundled.
    if (argc < 2) return 0;
    std::ifstream file(argv[1]);
    if (!file) throw std::runtime_error("Could not open parity file");
    std::string line;
    size_t rows=0, exact=0, correct=0, total=0;
    auto start=std::chrono::steady_clock::now();
    while (std::getline(file,line)) {
        const auto split=line.find('\t');
        const auto got=tokenize_characters(line.substr(0,split));
        size_t pos=split+1, index=0, matched=0;
        while (pos<line.size()) {
            size_t end=line.find('|',pos);
            if (end==std::string::npos) end=line.size();
            const auto expected=line.substr(pos,end-pos);
            if (index<got.size() && got[index]==expected) ++matched;
            else if (rows-exact<10) std::cerr<<"Row "<<rows<<" token "<<index<<": "<<expected<<" vs "<<(index<got.size()?got[index]:"-")<<"\n";
            pos=end+1;
            ++index;
        }
        rows++;
        total+=std::max(index,got.size());
        correct+=matched;
        if (index==got.size() && matched==index) ++exact;
    }
    const auto sec=std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count();
    std::cout<<exact<<"/"<<rows<<" exact, "<<correct<<"/"<<total<<" tokens in "<<sec<<" s.\n";
}
