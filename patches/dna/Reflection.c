#include "Compat.h"
#include "Sys.h"
#include "Heap.h"
#include "Type.h"
#include "System.RuntimeType.h"
#include "System.Array.h"
#include "System.String.h"

enum {
    BindDeclaredOnly = 2, BindInstance = 4, BindStatic = 8,
    BindPublic = 16, BindNonPublic = 32, BindFlattenHierarchy = 64,
    MethodAccessMask = 7, MethodPrivate = 1, MethodPublic = 6
};

static int methodMatches(const tMD_MethodDef* method, unsigned flags, int inherited) {
    unsigned access = method->flags & MethodAccessMask;
    if (method->name[0] == '.') return 0;
    if (inherited && access <= MethodPrivate) return 0;
    if (!(flags & (access == MethodPublic ? BindPublic : BindNonPublic))) return 0;
    if (!METHOD_ISSTATIC(method)) return (flags & BindInstance) != 0;
    return (flags & BindStatic) && (!inherited || (flags & BindFlattenHierarchy));
}

static U32 collectMethods(tMD_TypeDef* type, unsigned flags, HEAP_PTR result) {
    U32 count = 0;
    int inherited = 0;
    for (; type != NULL; type = type->pParent, inherited = 1) {
        MetaData_Fill_TypeDef(type, NULL, NULL);
        for (U32 index = 0; index < type->numMethods; ++index) {
            tMD_MethodDef* method = type->ppMethods ? type->ppMethods[index] :
                MetaData_GetTableRow(type->pMetaData, type->methodList + index);
            if (!method) continue;
            if (!methodMatches(method, flags, inherited)) continue;
            if (result != NULL) SystemArray_StoreElement(result, count, (PTR)&method);
            ++count;
        }
        if (flags & BindDeclaredOnly) break;
    }
    return count;
}

tAsyncCall* DiagnosticReflection_MethodHandles(PTR self, PTR parameters, PTR result) {
    const tRuntimeType* type = *(tRuntimeType**)parameters;
    unsigned flags = ((U32*)parameters)[1];
    HEAP_PTR methods = SystemArray_NewVector(types[TYPE_SYSTEM_ARRAY_INT32],
        collectMethods(type->pTypeDef, flags, NULL));
    Heap_MakeUndeletable(methods);
    collectMethods(type->pTypeDef, flags, methods);
    *(HEAP_PTR*)result = methods;
    Heap_MakeDeletable(methods);
    return NULL;
}

tAsyncCall* DiagnosticReflection_MethodName(PTR self, PTR parameters, PTR result) {
    const tMD_MethodDef* method = *(tMD_MethodDef**)parameters;
    *(HEAP_PTR*)result = SystemString_FromCharPtrASCII(method->name);
    return NULL;
}

tAsyncCall* DiagnosticReflection_DeclaringType(PTR self, PTR parameters, PTR result) {
    const tMD_MethodDef* method = *(tMD_MethodDef**)parameters;
    *(HEAP_PTR*)result = Type_GetTypeObject(method->pParentType);
    return NULL;
}

tAsyncCall* DiagnosticReflection_MethodFlags(PTR self, PTR parameters, PTR result) {
    *(U32*)result = (*(tMD_MethodDef**)parameters)->flags;
    return NULL;
}

static int matchesParameters(const tMD_MethodDef* method, HEAP_PTR requested) {
    U32 first = METHOD_ISSTATIC(method) ? 0 : 1;
    U32 count = SystemArray_GetLength(requested);
    if (method->isGenericDefinition || method->numberOfParameters != first + count) return 0;
    tRuntimeType **typesRequested = (tRuntimeType**)SystemArray_GetElements(requested);
    for (U32 i = 0; i < count; ++i)
        if (!typesRequested[i] || typesRequested[i]->pTypeDef != method->pParams[first + i].pTypeDef) return 0;
    return 1;
}

static tAsyncCall* DiagnosticReflection_MatchesParameters(PTR self, PTR parameters, PTR result) {
    *(U32*)result = matchesParameters(*(tMD_MethodDef**)parameters, ((HEAP_PTR*)parameters)[1]);
    return NULL;
}

static tAsyncCall* DiagnosticReflection_FindConstructor(PTR self, PTR parameters, PTR result) {
    tMD_TypeDef* type = (*(tRuntimeType**)parameters)->pTypeDef;
    HEAP_PTR requested = ((HEAP_PTR*)parameters)[1];
    *(PTR*)result = NULL;
    MetaData_Fill_TypeDef(type, NULL, NULL);
    if (type->isGenericDefinition) return NULL;
    for (U32 index = 0; index < type->numMethods; ++index) {
        tMD_MethodDef* method = type->ppMethods[index];
        if ((method->flags & MethodAccessMask) != MethodPublic || METHOD_ISSTATIC(method)) continue;
        if (!strcmp(method->name, ".ctor") && matchesParameters(method, requested)) {
            *(tMD_MethodDef**)result = method;
            break;
        }
    }
    return NULL;
}

tAsyncCall* DiagnosticReflection_TypeFlags(PTR self, PTR parameters, PTR result) {
    *(U32*)result = (*(tRuntimeType**)parameters)->pTypeDef->flags;
    return NULL;
}

tAsyncCall* DiagnosticActivator_CreateDefaultValue(PTR self, PTR parameters, PTR result) {
    tMD_TypeDef* type = (*(tRuntimeType**)parameters)->pTypeDef;
    // The empty Nullable<T> boxes to null. Other value types box zeroed storage.
    *(HEAP_PTR*)result = type->pGenericDefinition == types[TYPE_SYSTEM_NULLABLE] ? NULL : Heap_AllocType(type);
    return NULL;
}

tAsyncCall* DiagnosticMarshal_SizeOfValueType(PTR self, PTR parameters, PTR result) {
    const tMD_TypeDef* type = (*(tRuntimeType**)parameters)->pTypeDef;
    *(U32*)result = type->arrayElementSize;
    return NULL;
}

tAsyncCall* DiagnosticMarshal_PtrToStringAnsi(PTR self, PTR parameters, PTR result) {
    U8* text = *(U8**)parameters;
    *(HEAP_PTR*)result = text == NULL ? NULL : SystemString_FromCharPtrASCII(text);
    return NULL;
}

static HEAP_PTR copyReflectionBlob(BLOB_ source) {
    U32 length;
    PTR blob = MetaData_GetBlob(source, &length);
    HEAP_PTR result = SystemArray_NewVector(types[TYPE_SYSTEM_ARRAY_BYTE], length);
    memcpy(SystemArray_GetElements(result), blob, length);
    return result;
}

static U32 collectFields(tMD_TypeDef* type, unsigned flags, HEAP_PTR result) {
    U32 count = 0;
    int inherited = 0;
    for (; type; type = type->pParent, inherited = 1) {
        MetaData_Fill_TypeDef(type, NULL, NULL);
        if (type->ppFields) {
            for (U32 index = 0; index < type->numFields; ++index) {
                tMD_FieldDef* field = type->ppFields[index];
                unsigned access = field->flags & MethodAccessMask;
                if (inherited && access <= MethodPrivate) continue;
                if (!(flags & (access == MethodPublic ? BindPublic : BindNonPublic))) continue;
                if (FIELD_ISSTATIC(field)) {
                    if (!(flags & BindStatic) || (inherited && !(flags & BindFlattenHierarchy))) continue;
                } else if (!(flags & BindInstance)) continue;
                if (result) SystemArray_StoreElement(result, count, (PTR)&field);
                ++count;
            }
        }
        if (flags & BindDeclaredOnly) break;
    }
    return count;
}

static tAsyncCall* DiagnosticReflection_FieldHandles(PTR self, PTR parameters, PTR result) {
    tMD_TypeDef* type = (*(tRuntimeType**)parameters)->pTypeDef;
    U32 flags = ((U32*)parameters)[1];
    HEAP_PTR fields = SystemArray_NewVector(types[TYPE_SYSTEM_ARRAY_INT32], collectFields(type, flags, NULL));
    Heap_MakeUndeletable(fields);
    collectFields(type, flags, fields);
    *(HEAP_PTR*)result = fields;
    Heap_MakeDeletable(fields);
    return NULL;
}

static tAsyncCall* DiagnosticReflection_FieldName(PTR self, PTR parameters, PTR result) {
    const tMD_FieldDef* field = *(tMD_FieldDef**)parameters;
    *(HEAP_PTR*)result = SystemString_FromCharPtrASCII((U8*)field->name);
    return NULL;
}

static tAsyncCall* DiagnosticReflection_FieldType(PTR self, PTR parameters, PTR result) {
    const tMD_FieldDef* field = *(tMD_FieldDef**)parameters;
    *(HEAP_PTR*)result = Type_GetTypeObject(field->pType);
    return NULL;
}

static tAsyncCall* DiagnosticReflection_FieldDeclaringType(PTR self, PTR parameters, PTR result) {
    const tMD_FieldDef* field = *(tMD_FieldDef**)parameters;
    *(HEAP_PTR*)result = Type_GetTypeObject(field->pParentType);
    return NULL;
}

static tAsyncCall* DiagnosticReflection_FieldLiteral(PTR self, PTR parameters, PTR result) {
    const tMD_FieldDef* field = *(tMD_FieldDef**)parameters;
    const tMD_Constant* constant = FIELD_ISLITERAL(field) ? (const tMD_Constant*)field->pMemory : NULL;
    *((U32**)parameters)[1] = constant ? constant->type : 0;
    *(HEAP_PTR*)result = constant && constant->type != ELEMENT_TYPE_CLASS ?
        copyReflectionBlob(constant->value) : NULL;
    return NULL;
}

static tAsyncCall* DiagnosticReflection_ParameterCount(PTR self, PTR parameters, PTR result) {
    tMD_MethodDef* method = *(tMD_MethodDef**)parameters;
    *(U32*)result = method->numberOfParameters - (METHOD_ISSTATIC(method) ? 0 : 1);
    return NULL;
}

static tAsyncCall* DiagnosticReflection_ParameterType(PTR self, PTR parameters, PTR result) {
    tMD_MethodDef* method = *(tMD_MethodDef**)parameters;
    const U32 index = ((U32*)parameters)[1] + (METHOD_ISSTATIC(method) ? 0 : 1);
    *(HEAP_PTR*)result = Type_GetTypeObject(method->pParams[index].pTypeDef);
    return NULL;
}

static IDX_TABLE findParameter(tMD_MethodDef* method, U32 position) {
    tMetaData* metadata = method->pMetaData;
    U32 end = metadata->tables.numRows[MD_TABLE_PARAM] + 1;
    if (TABLE_OFS(method->tableIndex) < metadata->tables.numRows[MD_TABLE_METHODDEF]) {
        const tMD_MethodDef* next = MetaData_GetTableRow(metadata, method->tableIndex + 1);
        end = TABLE_OFS(next->paramList);
    }
    for (U32 row = TABLE_OFS(method->paramList); row && row < end; ++row) {
        IDX_TABLE token = MAKE_TABLE_INDEX(MD_TABLE_PARAM, row);
        const tMD_Param* parameter = MetaData_GetTableRow(metadata, token);
        if (parameter->sequence == position + 1) return token;
    }
    return 0;
}

static tAsyncCall* DiagnosticReflection_ParameterName(PTR self, PTR parameters, PTR result) {
    tMD_MethodDef* method = *(tMD_MethodDef**)parameters;
    IDX_TABLE token = findParameter(method, ((U32*)parameters)[1]);
    const tMD_Param* parameter = token ? MetaData_GetTableRow(method->pMetaData, token) : NULL;
    *(HEAP_PTR*)result = parameter && parameter->name[0] ?
        SystemString_FromCharPtrASCII((U8*)parameter->name) : NULL;
    return NULL;
}

static tAsyncCall* DiagnosticReflection_ParameterConstant(PTR self, PTR parameters, PTR result) {
    tMD_MethodDef* method = *(tMD_MethodDef**)parameters;
    IDX_TABLE token = findParameter(method, ((U32*)parameters)[1]);
    U32* kind = ((U32**)parameters)[2];
    *kind = 0;
    *(HEAP_PTR*)result = NULL;
    if (!token) return NULL;
    tMetaData* metadata = method->pMetaData;
    for (U32 row = 1; row <= metadata->tables.numRows[MD_TABLE_CONSTANT]; ++row) {
        const tMD_Constant* constant = MetaData_GetTableRow(metadata, MAKE_TABLE_INDEX(MD_TABLE_CONSTANT, row));
        if (constant->parent == token) {
            *kind = constant->type;
            if (constant->type != ELEMENT_TYPE_CLASS)
                *(HEAP_PTR*)result = copyReflectionBlob(constant->value);
            break;
        }
    }
    return NULL;
}

static HEAP_PTR attributeBlob(tMetaData* metadata, IDX_TABLE owner, tMD_TypeDef* requested) {
    // The supported game attributes are declared in the same module as their targets.
    if (metadata != requested->pMetaData) return NULL;
    U32 rows = metadata->tables.numRows[MD_TABLE_CUSTOMATTRIBUTE];
    for (U32 row = 1; row <= rows; ++row) {
        tMD_CustomAttribute* attribute = MetaData_GetTableRow(metadata,
            MAKE_TABLE_INDEX(MD_TABLE_CUSTOMATTRIBUTE, row));
        if (attribute->parent != owner || TABLE_ID(attribute->type) != MD_TABLE_METHODDEF) continue;
        tMD_MethodDef* constructor = MetaData_GetTableRow(metadata, attribute->type);
        if (MetaData_GetTypeDefFromMethodDef(constructor) != requested) continue;
        return copyReflectionBlob(attribute->value);
    }
    return NULL;
}

static tAsyncCall* DiagnosticAttributes_ReadType(PTR self, PTR parameters, PTR result) {
    tRuntimeType** args = (tRuntimeType**)parameters;
    tMD_TypeDef* owner = args[0]->pTypeDef;
    *(HEAP_PTR*)result = attributeBlob(owner->pMetaData, owner->tableIndex, args[1]->pTypeDef);
    return NULL;
}

static tAsyncCall* DiagnosticAttributes_ReadMethod(PTR self, PTR parameters, PTR result) {
    HEAP_PTR* args = (HEAP_PTR*)parameters;
    tMD_MethodDef* owner = *(tMD_MethodDef**)args[0];
    const tRuntimeType* requested = (tRuntimeType*)args[1];
    *(HEAP_PTR*)result = attributeBlob(owner->pMetaData, owner->tableIndex, requested->pTypeDef);
    return NULL;
}

#define DIAGNOSTIC_REFLECTION_CALLS \
    {"Platform", "GameAttributes", "ReadType", DiagnosticAttributes_ReadType, TYPE_SYSTEM_ARRAY_BYTE, 2, {TYPE_SYSTEM_TYPE, TYPE_SYSTEM_TYPE}}, \
    {"Platform", "GameAttributes", "ReadMethod", DiagnosticAttributes_ReadMethod, TYPE_SYSTEM_ARRAY_BYTE, 2, {TYPE_SYSTEM_OBJECT, TYPE_SYSTEM_TYPE}}, \
    {"System.Reflection", "DiagnosticReflection", "MethodHandles", DiagnosticReflection_MethodHandles, TYPE_SYSTEM_ARRAY_INT32, 2, {TYPE_SYSTEM_TYPE, TYPE_SYSTEM_INT32}}, \
    {NULL, NULL, "MethodName", DiagnosticReflection_MethodName, TYPE_SYSTEM_STRING, 1, {TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "DeclaringType", DiagnosticReflection_DeclaringType, TYPE_SYSTEM_TYPE, 1, {TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "MethodFlags", DiagnosticReflection_MethodFlags, TYPE_SYSTEM_INT32, 1, {TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "MatchesParameters", DiagnosticReflection_MatchesParameters, TYPE_SYSTEM_BOOLEAN, 2, {TYPE_SYSTEM_INTPTR, TYPE_SYSTEM_ARRAY_TYPE}}, \
    {NULL, NULL, "FindConstructor", DiagnosticReflection_FindConstructor, TYPE_SYSTEM_INTPTR, 2, {TYPE_SYSTEM_TYPE, TYPE_SYSTEM_ARRAY_TYPE}}, \
    {NULL, NULL, "ParameterCount", DiagnosticReflection_ParameterCount, TYPE_SYSTEM_INT32, 1, {TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "ParameterType", DiagnosticReflection_ParameterType, TYPE_SYSTEM_TYPE, 2, {TYPE_SYSTEM_INTPTR, TYPE_SYSTEM_INT32}}, \
    {NULL, NULL, "ParameterName", DiagnosticReflection_ParameterName, TYPE_SYSTEM_STRING, 2, {TYPE_SYSTEM_INTPTR, TYPE_SYSTEM_INT32}}, \
    {NULL, NULL, "ParameterConstant", DiagnosticReflection_ParameterConstant, TYPE_SYSTEM_ARRAY_BYTE, 3, {TYPE_SYSTEM_INTPTR, TYPE_SYSTEM_INT32, TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "FieldHandles", DiagnosticReflection_FieldHandles, TYPE_SYSTEM_ARRAY_INT32, 2, {TYPE_SYSTEM_TYPE, TYPE_SYSTEM_INT32}}, \
    {NULL, NULL, "FieldName", DiagnosticReflection_FieldName, TYPE_SYSTEM_STRING, 1, {TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "FieldType", DiagnosticReflection_FieldType, TYPE_SYSTEM_TYPE, 1, {TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "FieldDeclaringType", DiagnosticReflection_FieldDeclaringType, TYPE_SYSTEM_TYPE, 1, {TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "FieldLiteral", DiagnosticReflection_FieldLiteral, TYPE_SYSTEM_ARRAY_BYTE, 2, {TYPE_SYSTEM_INTPTR, TYPE_SYSTEM_INTPTR}}, \
    {NULL, NULL, "TypeFlags", DiagnosticReflection_TypeFlags, TYPE_SYSTEM_INT32, 1, {TYPE_SYSTEM_TYPE}}, \
    {"System", "Activator", "CreateDefaultValue", DiagnosticActivator_CreateDefaultValue, TYPE_SYSTEM_OBJECT, 1, {TYPE_SYSTEM_TYPE}}, \
    {"System.Runtime.InteropServices", "Marshal", "SizeOfValueType", DiagnosticMarshal_SizeOfValueType, TYPE_SYSTEM_INT32, 1, {TYPE_SYSTEM_TYPE}}, \
    {NULL, NULL, "PtrToStringAnsi", DiagnosticMarshal_PtrToStringAnsi, TYPE_SYSTEM_STRING, 1, {TYPE_SYSTEM_INTPTR}},
