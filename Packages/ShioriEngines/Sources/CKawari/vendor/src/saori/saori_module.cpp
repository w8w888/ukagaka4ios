//---------------------------------------------------------------------------
//
// "華和梨" for あれ以外の何か以外の何か
// SAORI インターフェース
//
//      Programed by Suikyo.
//
//  2002.09.05  Phase 8.1.0   導入
//  2005.06.05  Phase 8.2.3   ninix-aya対応
//
//---------------------------------------------------------------------------
#include "config.h"
#include "saori/saori_module.h"
#include "saori/saori_unique.h"
#ifdef ENABLE_SAORI_NATIVE
#	include "saori/saori_native.h"
#endif
#ifdef ENABLE_SAORI_JAVA
#	include "saori/saori_java.h"
#endif
#ifdef ENABLE_SAORI_PYTHON
#	include "saori/saori_python.h"
#endif
using namespace kawari_log;
//---------------------------------------------------------------------------
using namespace std;
using namespace saori;
#ifdef UKAGAKA_EMBEDDED
// Plugins built into the app (CSaori): found before any plugin file is looked for
#include "saori_builtin.h"
#include <cstdlib>
namespace saori{
class TModuleBuiltin : public TModule{
public:
	TModuleBuiltin(IModuleFactory &fac, const string &p) : TModule(fac, p, 0) {}
	bool Initialize(void) { return true; }
	bool Load(void) { return true; }
	bool Unload(void) { return true; }
	string Request(const string &reqstr){
		char *reply=ukagaka_saori_request(path.c_str(), reqstr.c_str());
		if (!reply) return "SAORI/1.0 500 Internal Server Error\r\n\r\n";
		string out(reply);
		free(reply);
		return out;
	}
};
class TModuleFactoryBuiltin : public IModuleFactory{
public:
	TModuleFactoryBuiltin(TKawariLogger &lgr) : IModuleFactory(lgr) {}
	TModule *CreateModule(const string &path){
		return ukagaka_saori_supports(path.c_str()) ? new TModuleBuiltin(*this, path) : NULL;
	}
	void DeleteModule(TModule *module) { delete module; }
};
}
#endif
//---------------------------------------------------------------------------
namespace saori{
//---------------------------------------------------------------------------
TModuleFactoryMaster::TModuleFactoryMaster(TKawariLogger &lgr)
	: IModuleFactory(lgr)
{
#ifdef UKAGAKA_EMBEDDED
	factory_list.push_back(new TModuleFactoryBuiltin(GetLogger()));
#endif
#ifdef ENABLE_SAORI_JAVA
	factory_list.push_back(new TModuleFactoryJava(GetLogger()));
#endif
#ifdef ENABLE_SAORI_PYTHON
	factory_list.push_back(new TModuleFactoryPython(GetLogger()));
#endif
#ifdef ENABLE_SAORI_NATIVE
	factory_list.push_back(new TUniqueModuleFactory(new TModuleFactoryNative(GetLogger())));
#endif
}
//---------------------------------------------------------------------------
// モジュールの検索と生成
// 戻り値: 生成に成功した場合、モジュール。失敗した場合、NULL。
TModule *TModuleFactoryMaster::CreateModule(const string &path){
	vector<IModuleFactory *>::iterator it=factory_list.begin();
	for (; it!=factory_list.end(); it++){
		TModule *ret=(*it)->CreateModule(path);
		if (ret) return ret;
	}
	return NULL;
}
//---------------------------------------------------------------------------
// モジュールの完全破棄
// ライブラリの場合はFreeLibraryすること。
void TModuleFactoryMaster::DeleteModule(TModule *module){
	IModuleFactory &factory=module->GetFactory();
	factory.DeleteModule(module);
}
//---------------------------------------------------------------------------
TModuleFactoryMaster::~TModuleFactoryMaster(){
	vector<IModuleFactory *>::iterator it=factory_list.begin();
	for (; it!=factory_list.end(); it++){
		IModuleFactory *factory=(*it);
		delete factory;
	}
}
//---------------------------------------------------------------------------
} // namespace saori
//---------------------------------------------------------------------------
