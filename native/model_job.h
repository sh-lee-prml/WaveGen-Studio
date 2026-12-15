#pragma once

// The UI can name only a component and an action. The script, installation,
// pinned manifest, download URLs and synchronization ticket are local.
namespace studio {
class ModelJob {
    HANDLE mapping_=nullptr;
    volatile LONG* shared_=nullptr;
    std::string ticket_,pack_,operation_;
public:
    ModelJob(const std::string& ticket,const std::string& pack,const std::string& operation)
        : ticket_(ticket),pack_(pack),operation_(operation) {
        const std::wstring key=L"Local\\WaveGenStudio-"+std::wstring(ticket_.begin(),ticket_.end());
        mapping_=CreateFileMappingW(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,0,12,key.c_str());
        if(mapping_&&GetLastError()!=ERROR_ALREADY_EXISTS)
            shared_=static_cast<volatile LONG*>(MapViewOfFile(mapping_,FILE_MAP_ALL_ACCESS,0,0,12));
        if(!shared_) {
            if(mapping_)CloseHandle(mapping_);
            throw std::runtime_error("Could not open the model progress channel");
        }
    }
    ModelJob(const ModelJob&)=delete;
    ModelJob& operator=(const ModelJob&)=delete;
    ~ModelJob(){UnmapViewOfFile(const_cast<LONG*>(shared_));CloseHandle(mapping_);}
    nlohmann::json status()const {
        static const char* stages[]={"preparing","downloading","checking","extracting","applying"};
        const LONG stage=std::clamp<LONG>(LONG(shared_[0]),0,4);
        return {{"id",ticket_},{"pack",pack_},{"operation",operation_},{"stage",stages[stage]},
            {"percent",std::clamp<LONG>(LONG(shared_[1]),0,100)},{"cancel_requested",shared_[2]!=0},
            {"can_cancel",operation_=="install"&&stage<4&&shared_[2]==0}};
    }
    bool cancel(const std::string& id){
        if(id!=ticket_||operation_!="install"||shared_[0]>=4)return false;
        InterlockedExchange(shared_+2,1);return true;
    }
    DWORD run(const std::filesystem::path& root) const {
        wchar_t folder[MAX_PATH];
        const auto count=GetSystemDirectoryW(folder,MAX_PATH);
        if(!count||count>=MAX_PATH)throw std::runtime_error("Windows PowerShell is unavailable");
        const auto ps=std::filesystem::path(folder)/"WindowsPowerShell"/"v1.0"/"powershell.exe";
        const auto script=root/"scripts"/"manage-model.ps1";
        auto args=L"\""+ps.wstring()+L"\" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \""+
            script.wstring()+L"\" -Pack "+std::wstring(pack_.begin(),pack_.end())+L" -Operation "+
            std::wstring(operation_.begin(),operation_.end())+L" -Ticket "+std::wstring(ticket_.begin(),ticket_.end());
        STARTUPINFOW info{};info.cb=sizeof(info);
        PROCESS_INFORMATION process{};
        if(!CreateProcessW(ps.c_str(),args.data(),nullptr,nullptr,FALSE,CREATE_NO_WINDOW,nullptr,root.c_str(),&info,&process))
            throw std::runtime_error("Unable to start the model installer");
        CloseHandle(process.hThread);
        DWORD result=1;
        if(WaitForSingleObject(process.hProcess,INFINITE)==WAIT_OBJECT_0)GetExitCodeProcess(process.hProcess,&result);
        CloseHandle(process.hProcess);return result;
    }
};
} // namespace studio
