---
name: oracle-vector-models
description: Known problems with loading ONNX embedding models into Oracle Database and using DBMS_VECTOR. Use before loading a model or debugging embeddings.
---

# ONNX models and DBMS_VECTOR

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

## Load a model straight from a URL

`DBMS_CLOUD.GET_OBJECT(credential_name => NULL, object_uri => <public URL>)` reads a public object into a
`BLOB` on the server. Pass that to
`DBMS_VECTOR.LOAD_ONNX_MODEL(model_name => ..., model_data => l_blob)`. This needs no bucket of your own,
no local download and no `DIRECTORY` object.

Uploading a model of about 90 MB through a generated SQL script of hex blocks failed in two applications
with `java.lang.OutOfMemoryError: Java heap space` in SQLcl.

## Check that a prebuilt model's link still works

A widely published Oracle Object Storage address for one embedding model returned `ObjectNotFound`. Make a
`HEAD` or `GET` request, and check for a 200 and a sensible `Content-Length`, before you rely on a link.

## Write a permanent script for loading the model

A trial that loads a model under a temporary name does not leave the model in place. The next use fails
with `ORA-40284: model does not exist`. The permanent script should drop and reload the model and check its
dimension. Check for the model in `USER_MINING_MODELS`; a setting that names it does not prove that it was
loaded.

## Extra privileges

A new schema needs these from an administrator, as each feature is first used:

| Privilege | Needed for |
|---|---|
| `CREATE MLE` | `mle create-module`, `CREATE MLE ENV` |
| `EXECUTE ON DBMS_CLOUD` | `GET_OBJECT` |
| `CREATE MINING MODEL` | `DBMS_VECTOR.LOAD_ONNX_MODEL` |

## `VECTOR_INFO` is text

`USER_MINING_MODEL_ATTRIBUTES.VECTOR_INFO` is `VARCHAR2(56)`, for example `"VECTOR(384,FLOAT32)"`. Get the
dimension with `REGEXP_SUBSTR(vector_info, '[0-9]+')`.
